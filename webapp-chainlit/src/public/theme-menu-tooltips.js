/**
 * Native tooltips for the Chainlit theme menu (title attribute).
 * The UI does not expose i18n for the title of each item; the tooltip language follows
 * the item's visible text (Chainlit sometimes leaves <html lang> in English).
 */
(function () {
  'use strict';

  var TOOLTIP_ES =
    'La app se adapta automáticamente al tema claro u oscuro de tu sistema.';
  var TOOLTIP_EN =
    "The app automatically matches your system's light or dark theme.";

  /** @type {Object.<string, string>} Visible label → title text. */
  var LABEL_TO_TOOLTIP = {
    'Usar tema del sistema': TOOLTIP_ES,
    'Seguir sistema': TOOLTIP_ES,
    'Use system theme': TOOLTIP_EN,
    'Follow System': TOOLTIP_EN,
  };

  /**
   * Normalizes whitespace in the text of a menu item.
   *
   * @param {string} text - Raw text.
   * @returns {string} Trimmed text without extra line breaks.
   */
  function normalizeMenuLabel(text) {
    return String(text || '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  /**
   * Sets the title on menu items that correspond to the «system» theme.
   *
   * @param {Document|ShadowRoot|null} root - Root in which to search for menuitems.
   * @returns {void}
   */
  function applySystemThemeTooltip(root) {
    if (!root || typeof root.querySelectorAll !== 'function') {
      return;
    }
    var items = root.querySelectorAll('[role="menuitem"]');
    for (var i = 0; i < items.length; i += 1) {
      var el = items[i];
      var label = normalizeMenuLabel(el.textContent);
      var tip = LABEL_TO_TOOLTIP[label];
      if (tip) {
        el.setAttribute('title', tip);
      }
    }
  }

  /**
   * Scans the document and the Chainlit shadow root if it exists.
   *
   * @returns {void}
   */
  function scanAllRoots() {
    applySystemThemeTooltip(document);
    if (window.cl_shadowRootElement) {
      applySystemThemeTooltip(window.cl_shadowRootElement);
    }
  }

  var observer = new MutationObserver(scanAllRoots);
  observer.observe(document.documentElement, {
    childList: true,
    subtree: true,
  });

  window.addEventListener('load', scanAllRoots);
  scanAllRoots();
})();
