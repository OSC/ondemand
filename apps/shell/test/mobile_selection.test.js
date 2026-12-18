'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const jsDir = path.join(__dirname, '..', 'public', 'javascripts');
const source = fs.readFileSync(path.join(jsDir, 'ood_shell.2.js'), 'utf8');
const lodash = require(path.join(jsDir, 'lodash-4.17.21', 'lodash.min.js'));

class Target {
  constructor() {
    this.listeners = {};
    this.children = [];
    this.attributes = {};
    this.disabled = false;
    this.style = {};
  }
  addEventListener(type, callback, options = {}) {
    (this.listeners[type] ||= []).push({ callback, capture: !!options.capture });
  }
  dispatch(type, fields = {}) {
    const event = {
      type, defaultPrevented: false, stopped: false,
      preventDefault() { this.defaultPrevented = true; },
      stopImmediatePropagation() { this.stopped = true; },
      ...fields
    };
    const listeners = (this.listeners[type] || []).slice().sort((a, b) => Number(b.capture) - Number(a.capture));
    for (const listener of listeners) {
      if (event.stopped) break;
      listener.callback(event);
    }
    return event;
  }
  appendChild(child) { this.children.push(child); child.parentNode = this; }
  remove() {
    this.parentNode.children = this.parentNode.children.filter((child) => child !== this);
    this.parentNode = null;
  }
  setAttribute(name, value) { this.attributes[name] = value; }
  getAttribute(name) { return this.attributes[name] ?? null; }
  removeAttribute(name) { delete this.attributes[name]; }
  contains(node) { return node === this.textNode; }
}

function setup({ touch = true, clipboard } = {}) {
  const screen = new Target();
  screen.textNode = {};
  screen.setAttribute('contenteditable', 'true');
  const doc = new Target();
  let selected = false;
  const selection = {
    get isCollapsed() { return !selected; },
    get rangeCount() { return selected ? 1 : 0; },
    getRangeAt() { return { commonAncestorContainer: screen.textNode }; },
    removeAllRanges() { selected = false; }
  };
  doc.getSelection = () => selection;
  doc.querySelector = () => screen;
  // Disconnect also resets the on-screen keys when they are installed.
  const controls = {
    terminal_keys: new Target(), terminal_keys_toggle: new Target(),
    '[data-modifier="ctrl"]': new Target(), '[data-modifier="alt"]': new Target()
  };
  const page = {
    createElement: () => new Target(),
    getElementById: id => controls[id],
    querySelector: selector => controls[selector]
  };
  const container = new Target();
  container.insertBefore = (child, before) => {
    container.children.splice(container.children.indexOf(before), 0, child);
    child.parentNode = container;
  };
  const frame = new Target();
  container.appendChild(frame);
  container.querySelector = () => frame.parentNode ? frame : null;
  doc.defaultView = { frameElement: frame };
  const writes = [];
  const pastes = [];
  if (clipboard === undefined) {
    clipboard = {
      writeText: (text) => { writes.push(text); return Promise.resolve(); },
      readText: () => Promise.resolve('paste\ntext')
    };
  }
  const term = {
    io: { print: jest.fn() },
    useDefaultWindowCopy: false,
    getDocument: () => doc,
    getSelectionText: () => selected ? 'selected text' : null,
    blur: jest.fn(),
    focus: jest.fn(),
    onPasteData_: (text) => pastes.push(text)
  };
  let htermTouches = 0;
  screen.addEventListener('touchstart', (event) => { htermTouches++; event.preventDefault(); });
  const context = vm.createContext({
    window: { matchMedia: () => ({ matches: touch }), setTimeout, clearTimeout },
    _: lodash,
    document: page,
    navigator: { maxTouchPoints: touch ? 1 : 0, clipboard },
    WebSocket: { OPEN: 1 }
  });
  vm.runInContext(source, context);
  const shell = new context.OodShell(container, '', '');
  shell.socket = { readyState: 1 };
  shell.term = term;
  shell.installMobileSelection(term);
  const toolbar = container.children.find((child) => child.className === 'ood-selection-toolbar');
  return {
    shell, term, screen, doc, toolbar, writes, pastes, selection, frame, container,
    get htermTouches() { return htermTouches; },
    select() { selected = true; doc.dispatch('selectionchange'); },
    deselect() { selected = false; doc.dispatch('selectionchange'); },
    ...(toolbar && { selectButton: toolbar.children[0], copy: toolbar.children[1],
      paste: toolbar.children[2], status: toolbar.children[3] })
  };
}

const flush = () => new Promise((resolve) => setImmediate(resolve));

test('leaves desktop behavior alone', () => {
  expect(setup({ touch: false }).toolbar).toBeUndefined();
});

test('selection mode passes browser touch defaults and restores hterm behavior', () => {
  const s = setup();
  expect(s.screen.dispatch('touchstart').defaultPrevented).toBe(true);
  s.selectButton.dispatch('click');
  expect(s.term.blur).toHaveBeenCalledTimes(1);
  expect(s.screen.getAttribute('contenteditable')).toBe('false');
  expect(s.screen.style.overscrollBehavior).toBe('contain');
  expect(s.term.useDefaultWindowCopy).toBe(true);
  expect(s.screen.dispatch('touchstart').defaultPrevented).toBe(false);
  expect(s.htermTouches).toBe(1);
  s.selectButton.dispatch('click');
  expect(s.screen.getAttribute('contenteditable')).toBe('true');
  expect(s.screen.style.overscrollBehavior).toBeUndefined();
  expect(s.term.useDefaultWindowCopy).toBe(false);
  expect(s.screen.dispatch('touchstart').defaultPrevented).toBe(true);
});

test('copy keeps the selection snapshot through focus loss during a tap', async () => {
  const s = setup();
  s.selectButton.dispatch('click');
  s.select();
  expect(s.copy.disabled).toBe(false);
  s.copy.dispatch('touchstart');
  s.deselect();
  expect(s.copy.disabled).toBe(false);
  s.copy.dispatch('click');
  await flush();
  expect(s.writes).toEqual(['selected text']);
  expect(s.selectButton.textContent).toBe('Select text');
  expect(s.status.textContent).toBe('Copied.');
});

test('cancelled copy gesture and ordinary deselection discard the snapshot', () => {
  const s = setup();
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('touchstart');
  s.deselect();
  s.copy.dispatch('touchcancel');
  expect(s.copy.disabled).toBe(true);
});

test('copy rejection is reported without leaving selection mode', async () => {
  const s = setup({ clipboard: { writeText: () => Promise.reject(new Error('denied')) } });
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('click');
  await flush();
  expect(s.status.textContent).toContain('Copy failed');
  expect(s.selectButton.textContent).toBe('Done');
});

test('paste works without a selection and delegates to hterm paste processing', async () => {
  const s = setup();
  s.paste.dispatch('click');
  await flush();
  expect(s.pastes).toEqual(['paste\ntext']);
  expect(s.status.textContent).toBe('Pasted.');
});

test('disabling paste on disconnect also prevents an in-flight paste', async () => {
  let finishRead;
  const readText = jest.fn(() => new Promise((resolve) => { finishRead = resolve; }));
  const s = setup({ clipboard: { readText } });
  s.paste.dispatch('click');
  s.shell.socket.readyState = 3;
  s.shell.closeTerminal({ code: 1000 });
  expect(s.paste.disabled).toBe(true);
  s.paste.dispatch('click');
  expect(readText).toHaveBeenCalledTimes(1);

  finishRead('too late');
  await flush();
  expect(s.pastes).toEqual([]);
  expect(s.status.textContent).toBe('Paste failed. The terminal has disconnected.');
});

test('paste rejection is reported and unavailable clipboard controls are disabled', async () => {
  const s = setup({ clipboard: { readText: () => Promise.reject(new Error('denied')) } });
  s.paste.dispatch('click');
  await flush();
  expect(s.status.textContent).toContain('Paste failed');
  const unavailable = setup({ clipboard: null });
  unavailable.selectButton.dispatch('click');
  unavailable.select();
  expect(unavailable.copy.disabled).toBe(true);
  expect(unavailable.paste.disabled).toBe(true);
});


test('authentication rejection removes the terminal and its selection toolbar', () => {
  const s = setup();
  s.shell.socket.readyState = 3;
  s.shell.closeTerminal({ code: 3146, reason: 'Authentication failed' });

  expect(s.container.children).not.toContain(s.toolbar);
  expect(s.container.children).not.toContain(s.frame);
  s.shell.installMobileSelection(s.term);
  expect(s.container.children.some((child) => child.className === 'ood-selection-toolbar')).toBe(false);
});

test('selection mode suppresses the keyboard focus gesture; ordinary taps still focus', () => {
  const s = setup();
  s.shell.installTouchKeyboard(s.term);
  const touch = { clientX: 10, clientY: 10 };
  const tap = () => {
    s.screen.dispatch('touchstart', { touches: [touch], timeStamp: 0 });
    s.screen.dispatch('touchend', { touches: [], changedTouches: [touch], timeStamp: 100 });
  };
  tap();
  expect(s.term.focus).toHaveBeenCalledTimes(1);
  s.selectButton.dispatch('click');
  tap();
  expect(s.term.focus).toHaveBeenCalledTimes(1);
  s.selectButton.dispatch('click');
  tap();
  expect(s.term.focus).toHaveBeenCalledTimes(2);
});


test('synchronous clipboard exceptions are reported', () => {
  const clipboard = {
    writeText: () => { throw new Error('denied'); },
    readText: () => { throw new Error('denied'); }
  };
  const s = setup({ clipboard });
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('click');
  expect(s.status.textContent).toContain('Copy failed');
  s.paste.dispatch('click');
  expect(s.status.textContent).toContain('Paste failed');
});

test('an earlier clipboard request does not clear a newer selection', async () => {
  let finishWrite;
  const clipboard = { writeText: () => new Promise((resolve) => { finishWrite = resolve; }) };
  const s = setup({ clipboard });
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('click');
  s.deselect();
  s.select();
  finishWrite();
  await flush();
  expect(s.selectButton.textContent).toBe('Done');
  expect(s.selection.rangeCount).toBe(1);
});

test('a delayed collapse of the copied selection does not keep selection mode open', async () => {
  let resolveCopy;
  const s = setup({ clipboard: { writeText: () => new Promise((done) => { resolveCopy = done; }) } });
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('click');
  s.deselect();
  resolveCopy();
  await flush();
  expect(s.status.textContent).toBe('Copied.');
  expect(s.selectButton.textContent).toBe('Select text');
});

test.each([true, false])('only the latest copy updates the toolbar (success=%s)', async (success) => {
  const pending = [];
  const clipboard = {
    writeText: () => new Promise((resolve, reject) => pending.push({ resolve, reject }))
  };
  const s = setup({ clipboard });
  s.selectButton.dispatch('click');
  s.select();
  s.copy.dispatch('click');
  s.copy.dispatch('click');

  if (success) pending[1].resolve();
  else pending[1].reject(new Error('denied'));
  await flush();
  if (success) pending[0].reject(new Error('denied'));
  else pending[0].resolve();
  await flush();

  expect(s.status.textContent).toContain(success ? 'Copied.' : 'Copy failed');
  expect(s.selectButton.textContent).toBe(success ? 'Select text' : 'Done');
});

test('ignores a second paste click while the clipboard read is pending', async () => {
  let finishRead;
  const readText = jest.fn(() => new Promise((resolve) => { finishRead = resolve; }));
  const s = setup({ clipboard: { readText } });

  s.paste.dispatch('click');
  expect(s.paste.disabled).toBe(true);
  s.paste.dispatch('click');
  expect(readText).toHaveBeenCalledTimes(1);

  finishRead('first');
  await flush();
  expect(s.pastes).toEqual(['first']);
  expect(s.paste.disabled).toBe(false);
});
