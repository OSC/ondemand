import { csrfToken, customizationsPath, safeViewingEnabled as serverSafeViewingEnabled } from './config';
import { OODAlertError } from './alert.js';

export const SAFE_VIEWING_CHANGE_EVENT = 'ood-safe-viewing-change';

export function isSafeViewingEnabled() {
  return document.documentElement.getAttribute('data-bs-theme') === 'dark'
    || document.documentElement.classList.contains('ood-safe-viewing');
}

export function initDarkMode() {
  const button = document.getElementById('ood_dark_mode_toggle');
  if (!button) {
    return;
  }

  // Trust server-rendered UserSettingStore (and default_to_dark_mode).
  applySafeViewing(serverSafeViewingEnabled());

  button.addEventListener('click', () => {
    const next = !isSafeViewingEnabled();
    applySafeViewing(next);
    persistSafeViewing(next);
  });
}

function applySafeViewing(enabled) {
  const html = document.documentElement;

  if (enabled) {
    html.setAttribute('data-bs-theme', 'dark');
    html.classList.add('ood-safe-viewing');
  } else {
    html.removeAttribute('data-bs-theme');
    html.classList.remove('ood-safe-viewing');
  }

  updateToggleButton(enabled);
  document.dispatchEvent(
    new CustomEvent(SAFE_VIEWING_CHANGE_EVENT, { detail: { enabled } })
  );
}

function updateToggleButton(enabled) {
  const button = document.getElementById('ood_dark_mode_toggle');
  if (!button) {
    return;
  }

  button.setAttribute('aria-pressed', enabled ? 'true' : 'false');
  button.classList.toggle('ood-theme-toggle--dark', enabled);
  button.title = enabled ? button.dataset.disableLabel : button.dataset.enableLabel;
}

function persistSafeViewing(enabled) {
  const body = new URLSearchParams();
  body.append('user_customization[set_safe_viewing]', enabled ? 'true' : 'false');

  return fetch(customizationsPath(), {
    method: 'POST',
    headers: {
      'X-CSRF-Token': csrfToken(),
      Accept: 'application/json',
    },
    body,
  }).then((response) => {
    if (!response.headers.get('content-type')?.includes('application/json')) {
      throw new Error(`Failed to persist safe viewing (${response.statusText})`);
    }

    return response.json();
  }).then((data) => {
    if (data.error_message) {
      throw new Error(`Failed to persist safe viewing (${data.error_message})`);
    }
  }).catch((e) => {
    // Since the server update failed, restore the previous setting
    applySafeViewing(!enabled);
    OODAlertError(e.message);
    console.error(e);
  });
}