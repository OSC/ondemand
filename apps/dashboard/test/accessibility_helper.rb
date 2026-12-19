# Accessibility checks to be performed on every page visit.
class ActiveSupport::TestCase
  CONTRAST_WATCH_SCRIPT = <<~'HEREDOC'
    const CONTRAST_EXEMPT = [
      // uppy draws its file preview icons over a separate svg
      '.uppy-Dashboard-Item-preview',
      // uppy's remove button is a white x drawn over a dark circle
      '.uppy-Dashboard-Item-action--remove',
      // uppy's modal close button sits outside the dashboard, over the dark overlay
      '.uppy-Dashboard-close',
    ].join(', ');

    function getLuminance(r, g, b) {
      // Matches step 1 under Tests/Procedure at https://www.w3.org/WAI/WCAG22/Techniques/general/G17
      const [rs, gs, bs] = [r, g, b].map(c => {
        c /= 255;
        return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
      });
      return 0.2126 * rs + 0.7152 * gs + 0.0722 * bs;
    }

    function getContrastRatio(color1, color2) {
      const c1 = parseColor(color1);
      const c2 = parseColor(color2);
      const l1 = getLuminance(c1.r, c1.g, c1.b);
      const l2 = getLuminance(c2.r, c2.g, c2.b);
      const lighter = Math.max(l1, l2);
      const darker  = Math.min(l1, l2);
      // Matches step 3 under Tests/Procedure at https://www.w3.org/WAI/WCAG22/Techniques/general/G17
      return (lighter + 0.05) / (darker + 0.05);
    }

    const NON_TEXT_RATIO = 3.0;

    // reads the first rgb() or rgba() in the string, so it also works on box-shadow values
    function parseColor(color) {
      const match = color.match(/rgba?\(([^)]+)\)/);
      if (!match) {
        throw `Could not read the color '${color}'`;
      }

      const parts = match[1].split(/[\s,\/]+/).filter(part => part !== '').map(parseFloat);
      return { r: parts[0], g: parts[1], b: parts[2], a: parts.length > 3 ? parts[3] : 1 };
    }

    // svgs use 'none' for fill or stroke that isn't painted
    function isTransparent(color) {
      return color === 'none' || parseColor(color).a === 0;
    }

    function blend(color, backdrop, opacity = 1) {
      const c = parseColor(color);
      const b = parseColor(backdrop);
      const alpha = c.a * opacity;
      const mix = (front, back) => Math.round(front * alpha + back * (1 - alpha));
      return `rgb(${mix(c.r, b.r)}, ${mix(c.g, b.g)}, ${mix(c.b, b.b)})`;
    }

    // passes when any one of the colors (fill, outline, border) has 3:1 with the background
    function checkNonText(el, label, colors, bg) {
      if (colors.length === 0) return;

      const ratios = colors.map(fg => ({ fg, ratio: getContrastRatio(fg, bg) }));
      const best = ratios.reduce((a, b) => (b.ratio > a.ratio ? b : a));
      if (best.ratio < NON_TEXT_RATIO) {
        reportViolation(el, label, best.fg, bg, best.ratio, NON_TEXT_RATIO);
      }
    }

    function isVisible(el) {
      if (!el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) {
        return false;
      }

      // svg sizes leave out the stroke, so a horizontal line is 0px tall
      const rect = el.getBoundingClientRect();
      return rect.width > 0 || rect.height > 0;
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

    // bootstrap tables color their cells with a translucent inset shadow
    function backgroundLayers(el) {
      const style = window.getComputedStyle(el);
      const layers = [style.backgroundColor];
      if (style.boxShadow.includes('9999px')) {
        layers.unshift(style.boxShadow);
      }
      return layers.filter(color => !isTransparent(color));
    }

    function ascendForBackground(el) {
      const layers = [];
      for (let current = el; current; current = current.parentElement) {
        layers.push(...backgroundLayers(current));
        if (layers.some(color => parseColor(color).a === 1)) {
          break;
        }
      }
      return layers.reverse().reduce((under, color) => blend(color, under), 'rgb(255, 255, 255)');
    }

    function elementPath(el) {
      return el.closest('[id]')?.id || el.getAttribute('class') || '';
    }

    function reportViolation(el, text, fg, bg, ratio, required) {
      const contrastViolation = {
        tag: el.tagName,
        text,
        fg, bg,
        ratio: Math.round(ratio * 100) / 100,
        required,
        path: elementPath(el)
      };
      throw `Contrast check failed. Failing element: ${JSON.stringify(contrastViolation)}`;
    }

    function checkText(el) {
      const style = window.getComputedStyle(el);
      const bg = ascendForBackground(el);
      const fg = blend(style.color, bg);

  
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
      const glyph = window.getComputedStyle(el, '::before');
      const colors = [glyph.color];
      if (parseFloat(glyph.webkitTextStrokeWidth) > 0) {
        colors.push(glyph.webkitTextStrokeColor);
      }
      checkNonText(el, `icon: ${el.className}`, colors.map(color => blend(color, bg)), bg);
    }

    // shapes in these are not drawn directly
    const SVG_NON_RENDERED = 'defs, clipPath, mask, marker, pattern, symbol';

    function checkSvgShape(el) {
      const svg = el.ownerSVGElement;
      if (!svg || el.closest(SVG_NON_RENDERED)) {
        return;
      }

      const bg = ascendForBackground(svg);
      const style = window.getComputedStyle(el);
      // skip fill and stroke that isn't painted, like invisible click areas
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

    // form fields and progress bars. buttons and links are identified by their text or icon,
    // which are checked separately, so their borders don't need 3:1
    // stricter than WCAG: progress bars are checked even when they show their value as text
    const COMPONENT_SELECTOR = [
      'input:not([type="hidden"]):not([type="button"]):not([type="submit"]):not([type="reset"]):not([type="image"])',
      'select', 'textarea', '[role="checkbox"]', '[role="radio"]', '[role="switch"]',
      '[role="textbox"]', '[role="combobox"]', '.progress-bar'
    ].join(', ');

    // the browser draws these itself unless they have appearance: none
    const NATIVE_WIDGET_SELECTOR = 'input[type="checkbox"], input[type="radio"], input[type="range"], input[type="color"]';

    function checkComponentBoundary(el) {
      if (!el.matches(COMPONENT_SELECTOR)) {
        return;
      }

      const style = window.getComputedStyle(el);
      if (style.appearance !== 'none' && el.matches(NATIVE_WIDGET_SELECTOR)) {
        const widget = { tag: el.tagName, type: el.type, path: elementPath(el) };
        throw `Contrast check failed. The browser draws this widget itself, so it can't be checked. ` +
          `Style it with appearance: none, like bootstrap's form-check-input: ${JSON.stringify(widget)}`;
      }

      const adjacent = ascendForBackground(el.parentElement);
      const colors = [style.backgroundColor];
      if (parseFloat(style.borderTopWidth) > 0 && style.borderTopStyle !== 'none') {
        colors.push(style.borderTopColor);
      }
      const visible = colors
        .filter(color => !isTransparent(color))
        .map(color => blend(color, adjacent));

      const name = el.getAttribute('aria-label') || el.getAttribute('name') || el.getAttribute('type') || el.className;
      checkNonText(el, `component boundary: ${el.tagName} ${name}`.trim(), visible, adjacent);
    }

    // .disabled is how bootstrap disables links, which can't take the disabled attribute
    const INACTIVE_SELECTOR = ':disabled, [aria-disabled="true"], .disabled';

    function checkElement(el) {
      if (el.nodeType !== Node.ELEMENT_NODE) return;
      if (el.classList.contains('sr-only') || el.classList.contains('visually-hidden')) return;
      if (!isVisible(el) || el.closest(CONTRAST_EXEMPT) || el.closest(INACTIVE_SELECTOR)) return;

      if (el instanceof SVGGeometryElement) {
        checkSvgShape(el);
      } else if (hasText(el)) {
        checkText(el);
      } else if (isIcon(el)) {
        checkIcon(el);
      }
      checkComponentBoundary(el);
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

