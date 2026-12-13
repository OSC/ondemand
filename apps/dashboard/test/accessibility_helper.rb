# Accessibility checks to be performed on every page visit.
class ActiveSupport::TestCase
  CONTRAST_WATCH_SCRIPT = <<~HEREDOC
    function getLuminance(r, g, b) {
      // Matches step 1 under Tests/Procedure at https://www.w3.org/WAI/WCAG22/Techniques/general/G17
      const [rs, gs, bs] = [r, g, b].map(c => {
        c /= 255;
        return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
      });
      return 0.2126 * rs + 0.7152 * gs + 0.0722 * bs;
    }

    function parse(color) {
      const inner = color.replace('rgb(', '').replace(')', '');
      values = inner.split(', ');
      return values;
    }

    function getContrastRatio(color1, color2) {
      const [r1,g1,b1] = parse(color1);
      const [r2,g2,b2] = parse(color2);
      const l1 = getLuminance(r1,g1,b1);
      const l2 = getLuminance(r2,g2,b2);
      const lighter = Math.max(l1, l2);
      const darker  = Math.min(l1, l2);
      // Matches step 3 under Tests/Procedure at https://www.w3.org/WAI/WCAG22/Techniques/general/G17
      return (lighter + 0.05) / (darker + 0.05);
    }

    const NON_TEXT_RATIO = 3.0;

    function parseColor(color) {
      const match = color && color.match(/rgba?\\(([^)]+)\\)/);
      if (!match) return null;

      const parts = match[1].split(/[\\s,\\/]+/).filter(part => part !== '').map(parseFloat);
      return { r: parts[0], g: parts[1], b: parts[2], a: parts.length > 3 ? parts[3] : 1 };
    }

    function isTransparent(color) {
      const parsed = parseColor(color);
      return !parsed || parsed.a === 0;
    }

    function blend(color, backdrop, opacity = 1) {
      const c = parseColor(color);
      const b = parseColor(backdrop);
      if (!c || !b) return null;

      const alpha = c.a * opacity;
      const mix = (front, back) => Math.round(front * alpha + back * (1 - alpha));
      return `rgb(${mix(c.r, b.r)}, ${mix(c.g, b.g)}, ${mix(c.b, b.b)})`;
    }

    // passes when any one of the colors (fill, outline, border) has 3:1 with the background
    function checkNonText(el, label, colors, bg) {
      const ratios = colors
        .filter(fg => fg)
        .map(fg => ({ fg, ratio: getContrastRatio(fg, bg) }));
      if (ratios.length === 0) return;

      const best = ratios.reduce((a, b) => (b.ratio > a.ratio ? b : a));
      if (best.ratio < NON_TEXT_RATIO) {
        reportViolation(el, label, best.fg, bg, best.ratio, NON_TEXT_RATIO);
      }
    }

    function isVisible(el) {
      const style = window.getComputedStyle(el);
      return style.display !== 'none'
        && style.visibility !== 'hidden'
        && style.opacity !== '0'
        && el.offsetWidth > 0;
    }

    function hasText(el){
      var textFound = false;
      el.childNodes.forEach((ch) => {
        if (ch.nodeType === 3) {
          if (ch.textContent.trim() !== '') {
            textFound = true;
          }
        }
      });
      return textFound;
    }

    // FontAwesome icons have no text, the glyph is in ::before
    function isIcon(el) {
      const before = window.getComputedStyle(el, '::before');
      const hasGlyph = !['none', 'normal', '""'].includes(before.content);
      return hasGlyph && /Font Awesome/i.test(before.fontFamily);
    }

    function getEffectiveBackground(el) {
      const style = window.getComputedStyle(el);
      const shadow = style.boxShadow;
    
      // bootstrap tables color their cells with a translucent inset shadow
      if (shadow && shadow !== 'none' && shadow.includes('9999px')) {
        const colorMatch = shadow.match(/rgba?\\([^)]+\\)/);
        if (colorMatch && !isTransparent(colorMatch[0])) {
          const under = isTransparent(style.backgroundColor) ? 'rgb(255, 255, 255)' : style.backgroundColor;
          return blend(colorMatch[0], under);
        }
      }
    
      return style.backgroundColor;
    }

    function ascendForBackground(el){
      const style = window.getComputedStyle(el);

      // ascend tree to get first defined background
      var current = el;
      var bg = getEffectiveBackground(el);
      while (bg === 'rgba(0, 0, 0, 0)') {
        let parent = current.parentElement;
        if (!parent) { // assume white if no background found
          bg = 'rgb(255, 255, 255)';
        } else {
          if (parent.hasAttribute('disabled')) return;
          
          bg = getEffectiveBackground(parent);
          current = parent;
        }
      }
      return bg;
    }

    function reportViolation(el, text, fg, bg, ratio, required) {
      const contrastViolation = {
        tag: el.tagName,
        text,
        fg, bg,
        ratio: Math.round(ratio * 100) / 100,
        required,
        path: el.closest('[id]')?.id || el.getAttribute('class') || ''
      };
      throw `Contrast check failed. Failing element: ${JSON.stringify(contrastViolation)}`;
    }

    function checkText(el) {
      const style = window.getComputedStyle(el);
      const fg = style.color;
      var bg = ascendForBackground(el)
      if (!fg || !bg) return;

  
      const ratio = getContrastRatio(fg, bg);
      const fontSize = parseFloat(style.fontSize);
      const isBold = parseInt(style.fontWeight) >= 700;
      // WCAG AA: 4.5:1 normal, 3:1 large (18pt / 14pt bold)
      const isLargeText = fontSize >= 24 || (isBold && fontSize >= 18.67);
      const required = isLargeText ? 3.0 : 4.5;
      if (ratio < required) {
        reportViolation(el, el.innerText?.slice(0, 50), fg, bg, ratio, required);
      }
    }

    function checkIcon(el) {
      const bg = ascendForBackground(el);
      if (!bg) return;

      const glyph = window.getComputedStyle(el, '::before');
      const colors = [glyph.color];
      if (parseFloat(glyph.webkitTextStrokeWidth) > 0) {
        colors.push(glyph.webkitTextStrokeColor);
      }
      checkNonText(el, `icon: ${el.className}`, colors.map(color => blend(color, bg)), bg);
    }

    // shapes in these are not drawn directly
    const SVG_NON_RENDERED = 'defs, clipPath, mask, marker, pattern, symbol';

    // svgs checked by hand: uppy draws its file preview icons over a separate svg,
    // and its remove button is a white x drawn over a dark circle
    const SVG_EXEMPT = '.uppy-Dashboard-Item-preview, .uppy-Dashboard-Item-action--remove';

    function checkSvgShape(el) {
      const svg = el.ownerSVGElement;
      if (!svg || el.closest(SVG_NON_RENDERED) || el.closest(SVG_EXEMPT)) {
        return;
      }
      if (!el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) {
        return;
      }

      const rect = el.getBoundingClientRect();
      if (rect.width === 0 && rect.height === 0) {
        return;
      }

      const bg = ascendForBackground(svg);
      if (!bg) return;

      // skip transparent paint (like click areas) and url() gradients
      const style = window.getComputedStyle(el);
      const colors = [];
      if (el.tagName !== 'line' && !isTransparent(style.fill)) {
        colors.push(blend(style.fill, bg, parseFloat(style.fillOpacity)));
      }
      if (!isTransparent(style.stroke) && parseFloat(style.strokeWidth) > 0) {
        colors.push(blend(style.stroke, bg, parseFloat(style.strokeOpacity)));
      }

      const label = `svg graphic: ${el.tagName} ${svg.getAttribute('class') || ''}`.trim();
      checkNonText(el, label, colors, bg);
    }

    // only form fields: buttons and links are identified by their text or icon,
    // which are checked separately, so their borders don't need 3:1
    const COMPONENT_SELECTOR = [
      'input:not([type="hidden"]):not([type="button"]):not([type="submit"]):not([type="reset"]):not([type="image"])',
      'select', 'textarea', '[role="checkbox"]', '[role="radio"]', '[role="switch"]',
      '[role="textbox"]', '[role="combobox"]'
    ].join(', ');

    // can't measure these when the browser draws them itself
    const NATIVE_WIDGET_SELECTOR = 'input[type="checkbox"], input[type="radio"], input[type="range"], input[type="color"]';

    function checkComponentBoundary(el) {
      if (!el.matches(COMPONENT_SELECTOR) || !el.parentElement) {
        return;
      }
      if (el.matches(':disabled') || el.closest('[aria-disabled="true"], .disabled')) {
        return;
      }

      const style = window.getComputedStyle(el);
      if (style.appearance !== 'none' && el.matches(NATIVE_WIDGET_SELECTOR)) {
        return;
      }

      const adjacent = ascendForBackground(el.parentElement);
      if (!adjacent) return;

      const colors = [style.backgroundColor];
      if (parseFloat(style.borderTopWidth) > 0 && style.borderTopStyle !== 'none') {
        colors.push(style.borderTopColor);
      }
      const visible = colors
        .filter(color => !isTransparent(color))
        .map(color => blend(color, adjacent));

      const name = el.getAttribute('aria-label') || el.getAttribute('name') || el.getAttribute('type') || '';
      checkNonText(el, `component boundary: ${el.tagName} ${name}`.trim(), visible, adjacent);
    }

    function checkProgressBar(el) {
      const hasValue = el.textContent.trim() !== '';
      if (!el.classList.contains('progress-bar') || hasValue || !el.parentElement) {
        return;
      }

      const track = ascendForBackground(el.parentElement);
      if (!track) return;

      const fill = blend(window.getComputedStyle(el).backgroundColor, track);
      checkNonText(el, 'progress bar', [fill], track);
    }

    function checkElement(el) {
      if (el.nodeType !== Node.ELEMENT_NODE) return;
      if (el.classList.contains('sr-only') || el.classList.contains('visually-hidden')) return;

      if (el instanceof SVGGeometryElement) {
        checkSvgShape(el);
        return;
      }

      if (!isVisible(el)) return;

      if (hasText(el)) {
        checkText(el);
      } else if (isIcon(el)) {
        checkIcon(el);
      }
      checkComponentBoundary(el);
      checkProgressBar(el);
    }

    function checkTree(root) {
      try {
        checkElement(root);
        if (root.nodeType === 1) {
          root.querySelectorAll('*').forEach(element => checkElement(element));
        }
      } catch (error) {
        throw `Failed checkTree on element '${root}' with error ${error}`;
      }
    }
      
    // Inject style tag to remove transitions
    if (!window.__styleTag) {
      window.__styleTag = document.createElement('style');
      document.head.appendChild(window.__styleTag);
    }
    
    if (!window.__changedElements) {
      window.__changedElements = [];
      const observer = new MutationObserver((mutations) => {
        mutations.forEach((mutation) => {
          mutation.addedNodes.forEach(node => window.__changedElements.push(node));
          if (mutation.type === 'attributes' && isVisible(mutation.target)) {
            window.__changedElements.push(mutation.target)
          }
        });
      });
      observer.observe(document.body, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['style', 'class', 'hidden', 'aria-hidden', 'disabled', 'aria-disabled']
      });

      // Scan whatever's already on the page if first run
      checkTree(document.body);
    } else {
      if (window.__changedElements.length > 0) {
        window.__styleTag.textContent = '* { transition: none !important; }';
        // subsequent runs only check changed elements
        window.__changedElements.forEach(node => checkTree(node))
        window.__changedElements = [];
        window.__styleTag.textContent = '';
      }
    }
  HEREDOC

  def inject_contrast_observer
    # MutationObserver callbacks run asynchronously. Yield one browser event-loop
    # turn so pending mutations are recorded before checking changed elements.
    # Capybara supplies the evaluate_async_script completion callback as
    # the last JavaScript argument, so use the last argument rather than
    # assuming the callback is arguments[0].
    page.evaluate_async_script(
      'setTimeout(arguments[arguments.length - 1], 0)'
    )
    page.execute_script(CONTRAST_WATCH_SCRIPT)
  end
end

