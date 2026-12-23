require "./page"
require "./context"
require "./types"
require "./error"
require "../cdp/dom/dom"
require "./util/quad"
require "./util/input/input"
require "./util/js"
require "base64"

module Rod
  # Element represents a DOM element.
  class Element < ::Cdp::Client
    include ::Cdp::Contextable
    include ::Cdp::Sessionable

    # Remote object reference from CDP
    property object : ::Cdp::Runtime::RemoteObject

    # Parent page
    property page : Page

    # Context for cancellation/timeout
    property ctx : Context

    # Sleeper for retry logic
    property sleeper : Proc(Rod::Utils::Sleeper)
    @e : EFunc?

    def initialize(@object : ::Cdp::Runtime::RemoteObject, @page : Page, @ctx : Context = Context.background, @sleeper = -> { Rod::Utils::Sleeper.new })
      @e = ->(err : Exception?) { @page.e(err) }
    end

    # e is the error handler for Must methods.
    # It calls the configured EFunc with the error.
    protected def e(err : Exception?) : Nil
      @e.try &.call(err)
    end

    # WithPanic returns an element clone with the specified panic function.
    # The fail must stop the current goroutine's execution immediately.
    def with_panic(fail : Proc(Exception, Nil)) : self
      new_obj = self.dup
      new_obj.panic_handler = fail
      new_obj
    end

    def panic_handler=(fail : Proc(Exception, Nil)) : Nil
      @e = Browser.gen_e(fail)
    end

    # ameba:disable Naming/AccessorMethodName
    def set_panic_handler(fail : Proc(Exception, Nil)) : Nil
      self.panic_handler = fail
    end

    protected def e_handler=(handler : EFunc?) : EFunc?
      @e = handler
    end

    # Get session ID from parent page
    def session_id : String?
      @page.session_id
    end

    # Context implementation
    def context : HTTP::Client::Context?
      @ctx
    end

    # Context returns a clone with the specified ctx for chained sub-operations.
    def context(ctx : Context) : Element
      new_obj = dup
      new_obj.ctx = ctx
      new_obj
    end

    # GetContext of current instance.
    # ameba:disable Naming/AccessorMethodName
    def get_context : Context
      @ctx
    end

    # Timeout returns a clone with the specified total timeout of all chained sub-operations.
    def timeout(d : Time::Span) : Element
      ctx, cancel = @ctx.with_timeout(d)
      val = TimeoutContextVal.new(@ctx, cancel)
      ctx_with_val = ctx.with_value(TIMEOUT_KEY, val)
      context(ctx_with_val)
    end

    # CancelTimeout cancels the current timeout context and returns a clone with the parent context.
    def cancel_timeout : Element
      val = @ctx.value(TIMEOUT_KEY).as?(TimeoutContextVal)
      raise "no timeout context to cancel" unless val
      val.cancel.call
      context(val.parent)
    end

    # WithCancel returns a clone with a context cancel function.
    def with_cancel : Tuple(Element, ->)
      ctx, cancel = @ctx.with_cancel
      {context(ctx), cancel}
    end

    # Sleeper returns a clone with the specified sleeper for chained sub-operations.
    def sleeper(sleeper : Proc(Rod::Utils::Sleeper)) : Element
      new_obj = dup
      new_obj.sleeper = sleeper
      new_obj
    end

    # String representation
    def to_s : String
      desc = @object.description
      desc ? "<#{desc}>" : "<Element>"
    end

    # Focus sets focus on the specified element.
    def focus : Nil
      scroll_into_view
      evaluate(EvalOptions.new(js: "() => this.focus()", by_value: true, user_gesture: true))
    end

    # Scroll into view
    def scroll_into_view : Nil
      cleanup = try_trace(Rod::TraceTypeInput, "scroll into view")
      @page.browser.try_slow_motion

      begin
        # go waits for the element's shape to stop changing across two repaints
        # before scrolling (`element.go:68-78` + `WaitStableRAF`).
        wait_stable_raf

        object_id = @object.object_id
        raise "Element has no object ID" unless object_id

        # `proto.DOMScrollIntoViewIfNeeded{...}.Call(el)` (`element.go:77`).
        ::Cdp::DOM::ScrollIntoViewIfNeeded.new(
          node_id: nil,
          backend_node_id: nil,
          object_id: object_id,
          rect: nil
        ).call(self)
      ensure
        cleanup.call
      end
    end

    # Click will press then release the button just like a human.
    # Before the action, it will try to scroll to the element, hover the mouse over it,
    # wait until the it's interactable and enabled.
    def click(button : String = "left", click_count : Int32 = 1) : Nil
      hover
      wait_enabled
      cleanup = try_trace(Rod::TraceTypeInput, "#{button} click")
      begin
        @page.context(@ctx).mouse.click(button, click_count)
      ensure
        cleanup.call
      end
    end

    # Tap will scroll to the element and tap it.
    # Before the action, it will try to scroll to the element and wait until it's interactable and enabled.
    def tap : Nil
      scroll_into_view
      wait_enabled
      pt = wait_interactable
      cleanup = try_trace(Rod::TraceTypeInput, "tap")
      begin
        @page.context(@ctx).touch.tap(pt.x, pt.y)
      ensure
        cleanup.call
      end
    end

    # Type is similar with Keyboard.Type.
    # Before the action, it will try to scroll to the element and focus on it.
    def type(*keys : Input::Key) : Nil
      focus
      @page.context(@ctx).keyboard.type(*keys)
    end

    # KeyActions is similar with Page.KeyActions.
    # Before the action, it will try to scroll to the element and focus on it.
    def key_actions : Keyboard::KeyActions
      focus
      @page.context(@ctx).keyboard.key_actions
    end

    # SelectText selects the text that matches the regular expression.
    # Before the action, it will try to scroll to the element and focus on it.
    def select_text(regex : String) : Nil
      focus
      cleanup = try_trace(Rod::TraceTypeInput, "select text: #{regex}")
      @page.browser.try_slow_motion

      begin
        # go evaluates the shared helper as a user gesture (`element.go:228-239`):
        # `function(e){e=this.value.match(new RegExp(e));e&&this.setSelectionRange(...)}`.
        evaluate(@page.eval_helper(Rod::JS::SELECT_TEXT, regex).by_user)
      ensure
        cleanup.call
      end
    end

    # SelectAllText selects all text
    # Before the action, it will try to scroll to the element and focus on it.
    def select_all_text : Nil
      focus
      cleanup = try_trace(Rod::TraceTypeInput, "select all text")
      @page.browser.try_slow_motion

      begin
        # A document range cannot select `<input>`/`<textarea>` contents, which
        # keep their selection in `selectionStart`/`selectionEnd`. go evaluates
        # `js.SelectAllText` (`function(){this.select()}`) as a user gesture
        # (`element.go:241-254`), so the following InsertText replaces the value.
        evaluate(@page.eval_helper(Rod::JS::SELECT_ALL_TEXT).by_user)
      ensure
        cleanup.call
      end
    end

    # Blur removes focus from the element.
    def blur : Nil
      evaluate(EvalOptions.new(js: "() => this.blur()", by_value: true, user_gesture: true))
    end

    # InputTime focuses on the element and inputs time to it.
    # Before the action, it will scroll to the element, wait until it's visible, enabled and writable.
    def input_time(t : Time) : Nil
      focus
      wait_enabled
      wait_writable
      cleanup = try_trace(Rod::TraceTypeInput, "input #{t}")

      begin
        # go evaluates the shared helper as a user gesture
        # (`el.Evaluate(evalHelper(js.InputTime, t.UnixNano()/1e6).ByUser())`,
        # `element.go:294-304`); the helper dispatches input/change through
        # `functions.inputEvent`.
        evaluate(@page.eval_helper(Rod::JS::INPUT_TIME, t.to_unix_ms).by_user)
      ensure
        cleanup.call
      end
    end

    # InputColor focuses on the element and inputs color to it.
    # Before the action, it will scroll to the element, wait until it's visible, enabled and writable.
    def input_color(color : String) : Nil
      focus
      wait_enabled
      wait_writable
      cleanup = try_trace(Rod::TraceTypeInput, "input #{color}")

      begin
        # go evaluates the shared helper, without a user gesture
        # (`el.Evaluate(evalHelper(js.InputColor, color))`, `element.go:315-327`).
        evaluate(@page.eval_helper(Rod::JS::INPUT_COLOR, color))
      ensure
        cleanup.call
      end
    end

    # Hover the mouse over the center of the element.
    # Before the action, it will try to scroll to the element and wait until it's interactable.
    def hover : Nil
      pt = wait_interactable
      @page.context(@ctx).mouse.move_to(pt)
    end

    # MoveMouseOut of the current element.
    def move_mouse_out : Nil
      shape_result = shape
      quads = shape_result.quads
      box = Rod::Util::Quad.box(quads)
      raise InvisibleShapeError.new(self) unless box
      x, y, width, _height = box
      @page.mouse.move_to(Point.new(x + width, y))
    end

    # Shape returns the content quads of the element.
    # A 4-sides polygon is not necessary a rectangle. 4-sides polygons can be apart from each other.
    # For example, we use 2 4-sides polygons to describe the shape below:
    #
    #   ____________          ____________
    #  /        ___/    =    /___________/    +     _________
    # /________/                                   /________/
    def shape : ::Cdp::DOM::GetContentQuadsResult
      object_id = @object.object_id
      raise "Element has no object ID" unless object_id
      # `proto.DOMGetContentQuads{...}.Call(el)` (`element.go:201-203`): the
      # element is the CDP client, so it supplies the context and session.
      ::Cdp::DOM::GetContentQuads.new(
        node_id: nil,
        backend_node_id: nil,
        object_id: object_id
      ).call(self)
    end

    # CanvasToImage gets image data of a canvas element.
    # Default format is image/png and quality is 0.92 in browser behavior.
    def canvas_to_image(format : String = "", quality : Float64 = -1.0) : Bytes
      res = eval("(format, quality) => this.toDataURL(format, quality)", format, quality)
      data_uri = res.value.try(&.as_s?) || ""
      _, bin = parse_data_uri(data_uri)
      bin
    end

    # Resource returns the src content of the current element.
    def resource : Bytes
      src = evaluate(@page.eval_helper(Rod::JS::RESOURCE).by_promise)
      url = src.value.try(&.as_s?) || ""
      @page.context(@ctx).get_resource(url)
    end

    # BackgroundImage returns the CSS background image resource of the element.
    def background_image : Bytes
      res = eval(%(() => window.getComputedStyle(this).backgroundImage.replace(/^url\\("/, '').replace(/"\\)$/, '')))
      url = res.value.try(&.as_s?) || ""
      @page.context(@ctx).get_resource(url)
    end

    # Screenshot of the area of the element.
    def screenshot(format : ::Cdp::Page::CaptureScreenshotFormat = ::Cdp::Page::CaptureScreenshotFormatPng, quality : Int32 = 0) : Bytes
      scroll_into_view

      opts = Cdp::Page::CaptureScreenshot.new
      # go builds `&proto.PageCaptureScreenshot{Quality: gson.Int(quality),
      # Format: format}` (`element.go:681-684`): `gson.Int` is a non-nil pointer,
      # so the quality is always transmitted (even `0`), while `Format` keeps its
      # `json:"format,omitempty"` tag, so an empty format is never sent and Chrome
      # keeps its `png` default.
      opts.format = format.empty? ? nil : format
      opts.quality = quality.to_i64

      bin = @page.context(@ctx).screenshot(false, opts)

      shape_result = shape
      if box_tuple = Rod::Util::Quad.box(shape_result.quads)
        x, y, width, height = box_tuple
        Rod::Util::Utils.crop_image(bin, quality,
          x.to_i,
          y.to_i,
          width.to_i,
          height.to_i
        )
      else
        raise "Failed to compute bounding box for element"
      end
    end

    private DATA_URI_REGEX = /\Adata:(.+?)?(;base64)?,/

    private def parse_data_uri(uri : String) : Tuple(String, Bytes)
      matches = DATA_URI_REGEX.match(uri)
      return {"", Bytes.new(0)} unless matches

      prefix_len = matches[0].size
      content_type = matches[1]? || ""
      encoded = uri.byte_slice(prefix_len, uri.bytesize - prefix_len) || ""

      begin
        {content_type, Base64.decode(encoded)}
      rescue
        {content_type, Bytes.new(0)}
      end
    end

    # Interactable checks if the element is interactable with cursor.
    # The cursor can be mouse, finger, stylus, etc.
    # If not interactable raises an error (NotInteractableError or subtypes).
    # Returns a point inside the element that can be used for interaction.
    def interactable : Point
      no_pointer_events = evaluate("() => getComputedStyle(this).pointerEvents === 'none'")
      if no_pointer_events.value.try(&.as_bool?) == true
        raise NoPointerEventsError.new(self)
      end

      shape_result = shape
      quads = shape_result.quads
      point = Rod::Util::Quad.one_point_inside(quads)
      if point.nil?
        raise InvisibleShapeError.new(self)
      end

      pt = point
      raise InvisibleShapeError.new(self) unless pt
      root = @page
      while iframe_el = root.element
        root = iframe_el.page
      end

      scroll = root.context(@ctx).eval("() => ({ x: window.scrollX, y: window.scrollY })").value
      scroll_x = scroll.try(&.[]?("x")).try(&.as_f?) || 0.0
      scroll_y = scroll.try(&.[]?("y")).try(&.as_f?) || 0.0

      x = (pt.x + scroll_x).to_i
      y = (pt.y + scroll_y).to_i

      begin
        el_at_point = @page.context(@ctx).element_from_point(x, y)
        # go returns the `ContainsElement` error as-is (`element.go:392-400`), so
        # a cross-world check surfaces instead of being read as "not covered",
        # which would report an unverifiable element as interactable.
        raise CoveredError.new(el_at_point) unless contains_element(el_at_point)
      rescue ex
        msg = ex.message.to_s
        if msg.includes?(::Cdp::ErrNodeNotFoundAtPos.message)
          raise InvisibleShapeError.new(self)
        end
        raise ex
      end

      pt
    end

    # WaitInteractable waits for the element to become interactable, like
    # go-rod's `utils.Retry(el.ctx, el.sleeper(), ...)` (`element.go:587-606`):
    # only a covered element retries, any other error stops the wait, and the
    # element context and sleeper decide when to give up.
    # Returns a point inside the element that can be used for interaction.
    def wait_interactable : Point
      cleanup = try_trace(Rod::TraceTypeWait, "interactable")
      begin
        out : Point? = nil
        err = Rod::Util::Utils.retry(@ctx, @sleeper.call) do
          scroll_into_view
          out = interactable
          {true, nil}
        rescue ex : CoveredError
          {false, nil}
        rescue ex
          {true, ex}
        end

        raise err if err
        result = out
        raise TimeoutError.new("Timeout waiting for interactable") unless result
        result
      ensure
        cleanup.call
      end
    end

    # Get element text content
    def text : String
      result = evaluate(@page.eval_helper(Rod::JS::TEXT))
      result.value.try(&.as_s?) || ""
    end

    # Get element HTML
    # go reads it through `DOM.getOuterHTML` (`element.go:491-498`); the port
    # evaluates `this.outerHTML`, which is byte-identical to the DOM serializer
    # for elements, attributes, `<template>`, SVG and script/textarea content.
    def html : String
      result = evaluate("() => this.outerHTML")
      result.value.to_s
    end

    # Get inner HTML
    def inner_html : String
      result = evaluate("() => this.innerHTML")
      result.value.to_s
    end

    # Get attribute value
    def attribute(name : String) : String?
      result = evaluate("(name) => this.getAttribute(name)", name)
      val = result.value
      val.nil? ? nil : val.to_s
    end

    # Get property value
    def property(name : String) : JSON::Any
      result = evaluate("(name) => this[name]", name)
      result.value || JSON::Any.new(nil)
    end

    # Set attribute
    def set_attribute(name : String, value : String) : Nil
      evaluate("(name, value) => this.setAttribute(name, value)", name, value)
    end

    # Input focuses on the element and inputs text to it.
    # Before the action, it will scroll to the element, wait until it's visible, enabled and writable.
    def input(text : String) : Nil
      focus
      wait_enabled
      wait_writable

      insert_error : Exception? = nil
      begin
        @page.context(@ctx).insert_text(text)
      rescue ex
        insert_error = ex
      end

      begin
        # go reuses the shared helper as a user gesture and ignores its error:
        # `_, _ = el.Evaluate(evalHelper(js.InputEvent).ByUser())`
        # (`element.go:278`).
        evaluate(@page.eval_helper(Rod::JS::INPUT_EVENT).by_user)
      rescue
        # Match Go behavior: ignore synthetic event errors.
      end

      if error = insert_error
        raise error
      end
    end

    # Check if element is visible, using go-rod's `js.Visible` helper.
    def visible? : Bool
      result = evaluate(@page.eval_helper(Rod::JS::VISIBLE))
      result.value.try(&.as_bool?) || false
    end

    # Check if element is enabled
    def enabled? : Bool
      result = evaluate("() => !this.disabled")
      result.value.try(&.as_bool?) || false
    end

    # Disabled checks if the element is disabled.
    def disabled? : Bool
      prop = property("disabled")
      prop.as_bool? || false
    end

    # SetFiles of the current file input element.
    # ameba:disable Naming/AccessorMethodName
    def set_files(paths : Array(String)) : Nil
      abs_paths = ::Rod::Util::Utils.absolute_paths(paths)
      # go's `fmt.Sprintf("set files: %v", absPaths)` formats the slice as
      # `[a b]` (`element.go:410-420`).
      cleanup = try_trace(Rod::TraceTypeInput, "set files: [#{abs_paths.join(" ")}]")
      @page.browser.try_slow_motion

      begin
        object_id = @object.object_id
        raise "Element has no object ID" unless object_id
        # `proto.DOMSetFileInputFiles{...}.Call(el)` (`element.go:410-420`).
        ::Cdp::DOM::SetFileInputFiles.new(files: abs_paths, object_id: object_id, node_id: nil, backend_node_id: nil).call(self)
      ensure
        cleanup.call
      end
    end

    # Select selects/deselects options in a <select> element.
    def select(selectors : Array(String), selected : Bool = true, t : String = SelectorType::Text) : Nil
      focus
      cleanup = try_trace(Rod::TraceTypeInput, %(select "#{selectors.join("; ")}"))
      @page.browser.try_slow_motion

      begin
        res = evaluate(@page.eval_helper(Rod::JS::SELECT, selectors, selected, t).by_user)
        unless res.value.try(&.as_bool?) == true
          raise NotFoundError.new("Element not found")
        end
      ensure
        cleanup.call
      end
    end

    # Equal checks if two elements are the same.
    def equal(elm : Element) : Bool
      result = evaluate("(elm) => this === elm", elm.object)
      result.value.try(&.as_bool?) || false
    end

    # GetXPath returns the xpath of the element.
    #
    # go evaluates the helper on the element (`el.Evaluate(evalHelper(
    # js.GetXPath, optimized))`, `element.go:747-754`), so the element's remote
    # object is `this`. Running it on the page left `this` unbound and every
    # element answered "/".
    def get_xpath(optimized : Bool = false) : String
      opts = @page.eval_helper(Rod::JS::GET_XPATH, optimized)
      opts.by_value = true
      res = evaluate(opts)
      res.value.try(&.as_s?) || ""
    end

    # WaitLoad for element like <img>.
    def wait_load : Nil
      cleanup = try_trace(Rod::TraceTypeWait, "load")
      begin
        evaluate(@page.eval_helper(Rod::JS::WAIT_LOAD).by_promise)
      ensure
        cleanup.call
      end
    end

    # WaitStableRAF waits for no shape changes across consecutive animation frames.
    def wait_stable_raf : Nil
      wait_visible

      # go only defers the span once `WaitVisible` succeeded
      # (`element.go:556-570`).
      cleanup = try_trace(Rod::TraceTypeWait, "stable RAF")
      begin
        shape_json : String? = nil
        loop do
          @page.context(@ctx).wait_repaint
          current = shape.to_json
          break if shape_json == current
          shape_json = current
        end
      ensure
        cleanup.call
      end
    end

    # WaitStable waits until no shape or position change for d duration.
    def wait_stable(duration : Time::Span = 100.milliseconds) : Nil
      wait_visible

      # go defers the span after `WaitVisible` and races a ticker with the
      # element context (`element.go:519-550`), so a deadline or cancel stops the
      # loop immediately instead of sleeping out the interval.
      cleanup = try_trace(Rod::TraceTypeWait, "stable")
      begin
        last_shape = shape.to_json
        loop do
          select
          when @ctx.done.receive?
            raise @ctx.err || ContextCanceledError.new("context cancelled")
          when timeout(duration)
          end

          current_shape = shape.to_json
          break if current_shape == last_shape
          last_shape = current_shape
        end
      ensure
        cleanup.call
      end
    end

    # Wait until the js returns true with this element bound as `this`.
    # go's `Element.Wait` has no trace span (`element.go:608-610`); only the
    # `Wait*` wrappers add one, so this method stays silent.
    def wait(opts : EvalOptions) : Nil
      @page.context(@ctx).sleeper(@sleeper).wait(opts.this(@object))
    end

    # Wait for element to be visible
    def wait_visible : Nil
      cleanup = try_trace(Rod::TraceTypeWait, "visible")
      begin
        wait(@page.eval_helper(Rod::JS::VISIBLE))
      ensure
        cleanup.call
      end
    end

    # Wait for element to be enabled
    def wait_enabled : Nil
      cleanup = try_trace(Rod::TraceTypeWait, "enabled")
      begin
        wait(@page.eval_opts("() => !this.disabled").by_promise)
      ensure
        cleanup.call
      end
    end

    # Wait until the element is writable (not readonly).
    def wait_writable : Nil
      cleanup = try_trace(Rod::TraceTypeWait, "writable")
      begin
        wait(@page.eval_opts("() => !this.readonly").by_promise)
      ensure
        cleanup.call
      end
    end

    # Wait for element to be invisible
    def wait_invisible : Nil
      cleanup = try_trace(Rod::TraceTypeWait, "invisible")
      begin
        wait(@page.eval_helper(Rod::JS::INVISIBLE))
      ensure
        cleanup.call
      end
    end

    # Release the remote object
    def release : Nil
      @page.context(@ctx).release(@object)
    end

    # Remove element from DOM
    def remove : Nil
      evaluate("() => this.remove()")
      release
    end

    # Evaluate JavaScript with this element as context
    def evaluate(js : String, *params) : ::Cdp::Runtime::RemoteObject
      js_args = [] of EvalOptions::JsArg
      params.each do |param|
        case param
        when JSON::Any, JS::Function, ::Cdp::Runtime::RemoteObject, String, Int32, Int64, Float64, Bool, Nil
          js_args << param
        else
          js_args << JSON.parse(param.to_json)
        end
      end

      opts = EvalOptions.new(
        by_value: true,
        await_promise: false,
        this_obj: @object,
        js: js,
        js_args: js_args,
        user_gesture: false
      )
      @page.context(@ctx).evaluate(opts)
    end

    # Eval is a shortcut for evaluate with AwaitPromise enabled.
    def eval(js : String, *params) : ::Cdp::Runtime::RemoteObject
      opts = @page.eval_opts(js, *params)
      opts.await_promise = true
      evaluate(opts)
    end

    # Evaluate is a shortcut of Page.evaluate with this object bound as `this`.
    def evaluate(opts : EvalOptions) : ::Cdp::Runtime::RemoteObject
      @page.context(@ctx).evaluate(opts.this(@object))
    end

    # Find element using JavaScript function with this element as context.
    # go-rod probes once with `NotFoundSleeper` inside the element's own context
    # and hands the result this element's sleeper (`query.go:501-508`).
    def element_by_js(opts : EvalOptions) : Element
      opts_with_this = opts.this(@object)
      found = @page.context(@ctx).sleeper(Rod.not_found_sleeper).element_by_js(opts_with_this)
      found.sleeper(@sleeper)
    end

    # Find elements using JavaScript function with this element as context.
    def elements_by_js(opts : EvalOptions) : Elements
      opts_with_this = opts.this(@object)
      @page.context(@ctx).elements_by_js(opts_with_this)
    end

    # Check if child element exists matching the CSS selector.
    # Returns tuple of {found, element} where element is nil if not found.
    def has(selector : String) : Tuple(Bool, Element?)
      el = element(selector)
      {true, el}
    rescue ElementNotFoundError
      {false, nil}
    end

    # Check if child element exists matching the XPath selector.
    # Returns tuple of {found, element} where element is nil if not found.
    def has_x(xpath : String) : Tuple(Bool, Element?)
      el = element_x(xpath)
      {true, el}
    rescue ElementNotFoundError
      {false, nil}
    end

    # Check if child element exists matching the CSS selector and text regex.
    # Returns tuple of {found, element} where element is nil if not found.
    def has_r(selector : String, regex : String) : Tuple(Bool, Element?)
      el = element_r(selector, regex)
      {true, el}
    rescue ElementNotFoundError
      {false, nil}
    end

    # Matches checks if the element can be selected by the css selector.
    def matches(selector : String) : Bool
      result = evaluate("(s) => this.matches(s)", selector)
      result.value.try(&.as_bool?) || false
    end

    # ContainsElement check if the target is equal or inside the element.
    def contains_element(target : Element) : Bool
      # go evaluates the shared helper with the target's remote object
      # (`el.Evaluate(evalHelper(js.ContainsElement, target.Object))`,
      # `element.go:473-480`).
      result = evaluate(@page.eval_helper(Rod::JS::CONTAINS_ELEMENT, target.object))
      result.value.try(&.as_bool?) || false
    end

    # Describe the current element. The depth is the maximum depth at which children should be retrieved, defaults to 1,
    # use -1 for the entire subtree or provide an integer larger than 0.
    # The pierce decides whether or not iframes and shadow roots should be traversed when returning the subtree.
    def describe(depth : Int32 = 1, pierce : Bool = false) : ::Cdp::DOM::Node
      object_id = @object.object_id
      raise "Element has no object ID" unless object_id

      req = ::Cdp::DOM::DescribeNode.new(
        node_id: nil,
        backend_node_id: nil,
        object_id: object_id,
        depth: depth.to_i64,
        pierce: pierce
      )
      # go passes the element as the CDP client (`proto.DOMDescribeNode{...}.Call(el)`,
      # `element.go:425-434`) and `proto.call` takes the context from
      # `Element.GetContext()` (`lib/proto/a_interface.go:50-57`), so an
      # `Element#timeout`/`#context` clone covers this request too.
      req.call(self).node
    end

    # ShadowRoot returns the shadow root of this element.
    def shadow_root : Element
      node = describe(1, false)

      shadow_roots = node.shadow_roots
      if shadow_roots.nil? || shadow_roots.empty?
        raise NoShadowRootError.new(self)
      end

      backend_node_id = shadow_roots[0].backend_node_id
      req = ::Cdp::DOM::ResolveNode.new(
        node_id: nil,
        backend_node_id: backend_node_id,
        object_group: nil,
        execution_context_id: nil
      )
      # `proto.DOMResolveNode{...}.Call(el)` (`element.go:448-451`), then go
      # builds the element from `el.page.Context(el.ctx)` (`element.go:456`), so
      # the shadow root carries the element's context and gets the same JS-context
      # resolution as every other object-based element.
      result = req.call(self)
      @page.context(@ctx).element_from_object(result.object)
    end

    # Frame creates a page instance that represents the iframe.
    # Go parity: returns a cloned page even when frame_id is empty.
    def frame : Page
      node = describe(1, false)
      frame_id = node.frame_id || ""

      # Clone page with new frame ID. go copies `*el.page` and then replaces the
      # frame id, JS context, element and sleeper (`element.go:458-471`), so the
      # clone keeps the page's panic function; carry it over explicitly.
      session_id = @page.session_id.try { |sid| SessionID.new(sid) }
      clone = Page.new(@page.browser, @page.target_id, session_id, FrameID.new(frame_id), @page.ctx, @sleeper, self)
      clone.e_handler = @page.e_handler
      # go copies `*el.page`, so the frame keeps that page's root (`page.go:297`).
      clone.root = @page.root_page
      clone
    end

    # Find single child element by CSS selector.
    # Raises NotFoundError if element not found.
    def element(selector : String) : Element
      element_by_js(@page.eval_helper(Rod::JS::ELEMENT, selector))
    end

    # Find single child element by XPath selector.
    # Raises NotFoundError if element not found.
    def element_x(xpath : String) : Element
      element_by_js(@page.eval_helper(Rod::JS::ELEMENT_X, xpath))
    end

    # Find single child element by CSS selector with text matching regex.
    # Raises NotFoundError if element not found.
    def element_r(selector : String, regex : String) : Element
      element_by_js(@page.eval_helper(Rod::JS::ELEMENT_R, selector, regex))
    end

    # Find all child elements matching CSS selector.
    # Returns empty Elements if none found.
    def elements(selector : String) : Elements
      elements_by_js(@page.eval_helper(Rod::JS::ELEMENTS, selector))
    end

    # Find all child elements matching XPath selector.
    # Returns empty Elements if none found.
    def elements_x(xpath : String) : Elements
      elements_by_js(@page.eval_helper(Rod::JS::ELEMENTS_X, xpath))
    end

    # Get parent element, or nil if no parent.
    def parent : Element?
      opts = EvalOptions.new(js: "function() { return this.parentElement }")
      begin
        element_by_js(opts)
      rescue ElementNotFoundError
        nil
      end
    end

    # Get ancestor elements that match the selector, nearest first.
    def parents(selector : String) : Elements
      elements_by_js(@page.eval_helper(Rod::JS::PARENTS, selector))
    end

    # Get next sibling element, or nil if none.
    def next : Element?
      opts = EvalOptions.new(js: "function() { return this.nextElementSibling }")
      begin
        element_by_js(opts)
      rescue ElementNotFoundError
        nil
      end
    end

    # Get previous sibling element, or nil if none.
    def previous : Element?
      opts = EvalOptions.new(js: "function() { return this.previousElementSibling }")
      begin
        element_by_js(opts)
      rescue ElementNotFoundError
        nil
      end
    end

    # Call implements `Cdp::Client` like go's `Element.Call` (`element.go:723-725`):
    # the element itself is the CDP client for its own requests, so `Cdp.call`
    # picks up `#context` and `#session_id` from it.
    def call(context : HTTP::Client::Context?, session_id : String?, method : String, params : JSON::Any) : Bytes
      @page.call(context, session_id, method, params)
    end
  end

  # Elements is a collection of Element objects with helper methods.
  # Provides convenient access to first/last elements and emptiness checks.
  struct Elements
    include Enumerable(Element)

    # Internal array storage
    @elements : Array(Element)

    # Create empty Elements collection
    def initialize
      @elements = [] of Element
    end

    # Create from existing array
    def initialize(@elements : Array(Element))
    end

    # Create from elements
    def self.[](*elements : Element)
      new(elements.to_a)
    end

    # Returns the first element, or nil if the list is empty.
    def first : Element?
      @elements.first?
    end

    # Returns the last element, or nil if the list is empty.
    def last : Element?
      @elements.last?
    end

    # Returns true if the list is empty.
    def empty? : Bool
      @elements.empty?
    end

    # Returns true if the list is not empty.
    def any? : Bool
      !empty?
    end

    # Returns the number of elements.
    def size : Int32
      @elements.size
    end

    # Iterate over elements
    def each(&block : Element ->)
      @elements.each(&block)
    end

    # Access element by index
    def [](index : Int) : Element
      @elements[index]
    end

    # Access element by index with bounds check
    def []?(index : Int) : Element?
      @elements[index]?
    end

    # Add element to collection
    def <<(element : Element)
      @elements << element
      self
    end

    # Concatenate with another collection
    def concat(other : Elements)
      @elements.concat(other.@elements)
      self
    end

    # Map to array
    def map(&block : Element -> T) forall T
      @elements.map(&block)
    end

    # Filter elements
    def select(&block : Element -> Bool)
      Elements.new(@elements.select(&block))
    end

    # Convert to array
    def to_a : Array(Element)
      @elements.dup
    end
  end
end
