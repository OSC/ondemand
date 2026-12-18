import ClipboardJS from 'clipboard';
import {CONTENTID} from './data_table.js';
import {EVENTNAME as SWAL_EVENTNAME} from './sweet_alert.js';
import {EVENTNAME as FILEOPS_EVENTNAME} from './file_ops.js';
import { csrfToken } from '../config.js';
import { OODAlertError } from '../alert.js';

export {EVENTNAME};

const EVENTNAME = {
  clearClipboard: 'clearClipboard',
  updateClipboard: 'updateClipboard',
  updateClipboardView: 'updateClipboardView',
}

jQuery(function () {

  var clipBoard = new ClipBoard();

  $("#copy-move-btn").on("click", function () {
    // Default to copy unless a cut overrides this.
    localStorage.setItem('filesClipboardAction', 'copy');
    
    let table = $(CONTENTID).DataTable();
    let selection = table.rows({ selected: true }).data();

    const eventData = {
      selection: selection
    };

    $(CONTENTID).trigger(EVENTNAME.updateClipboard, eventData);

  });

  $(document).on('click', '.copy-symlink', function (event) {
    event.preventDefault();
    const selection = $(CONTENTID).DataTable().rows(Number(event.currentTarget.dataset.rowIndex)).data();
    localStorage.setItem('filesClipboardAction', 'copy');
    $(CONTENTID).trigger(EVENTNAME.updateClipboard, { selection });
  });

  $(document).on('keydown', function (e) {
    if (!(e.ctrlKey || e.metaKey)) {
      return;
    }

    // Keep browser copy/paste in text fields; allow shortcuts on file-selection checkboxes.
    const tag = e.target.tagName ? e.target.tagName.toLowerCase() : '';
    const type = e.target.type ? e.target.type.toLowerCase() : '';
    if (e.target.isContentEditable || tag === 'textarea' || tag === 'select' ||
        (tag === 'input' && type !== 'checkbox')) {
      return;
    }

    const key = e.key.toLowerCase();
    if (key === 'c' || key === 'x') {
      const selection = $(CONTENTID).DataTable().rows({ selected: true }).data();
      if (selection.length > 0) {
        e.preventDefault();
        $("#copy-move-btn").trigger('click');
        localStorage.setItem('filesClipboardAction', key === 'x' ? 'move' : 'copy');
      }
    } else if (key === 'v') {
      const action = localStorage.getItem('filesClipboardAction') || 'copy';
      const buttonId = action === 'move' ? 'clipboard-move-to-dir' : 'clipboard-copy-to-dir';
      const button = document.getElementById(buttonId);
      if (button) {
        e.preventDefault();
        button.click();
      }
    }
  });

  $(CONTENTID).on('success', function (e) {
    $(e.trigger).tooltip({ title: 'Copied path to clipboard!', trigger: 'manual', placement: 'bottom' }).tooltip('show');
    setTimeout(() => $(e.trigger).tooltip('hide'), 2000);
    e.clearSelection();
  });

  $(CONTENTID).on('error', function (e) {
    e.clearSelection();
  });

  $(CONTENTID).on(EVENTNAME.clearClipboard, function (e, options) {
    clipBoard.clearClipboard();
    clipBoard.updateViewForClipboard();
  });

  $(CONTENTID).on(EVENTNAME.updateClipboard, function (e, options) {
    if (options.selection.length == 0) {
      OODAlertError('Select a file, files, or directory to copy or move. You have selected none.');
      $(CONTENTID).trigger(EVENTNAME.clearClipboard);

    } else {
      clipBoard.updateClipboardFromSelection(options.selection);
      clipBoard.updateViewForClipboard();
    }
  });

  $(CONTENTID).on(EVENTNAME.updateClipboardView, function (e, options) {
    clipBoard.updateViewForClipboard();
  });


});

class ClipBoard {
  _clipBoard = null;

  constructor() {
    this._clipBoard = new ClipboardJS('#copy-path');
    this.updateViewForClipboard();
  }

  getClipBoard() {
    return this._clipBoard;
  }

  clearClipboard() {
    localStorage.removeItem('filesClipboard');
    localStorage.removeItem('filesClipboardAction');
  }

  updateClipboardFromSelection(selection) {
    if (selection.length == 0) {
      this.clearClipboard();
    } else {
      const rows = selection.toArray();
      let clipboardData = {
        from: history.state.currentDirectory,
        from_fs: history.state.currentFilesystem,
        copyLinkOnly: rows.some(file => file.dangling_symlink),
        files: rows.map((f) => {
          return { directory: f.type == 'd', name: f.name };
        })
      };

      localStorage.setItem('filesClipboard', JSON.stringify(clipboardData));
    }
  }

  updateViewForClipboard() {
    let clipboard = JSON.parse(localStorage.getItem('filesClipboard') || '{}');

    const clipboardContainer = document.getElementById('clipboard');
    clipboardContainer.innerHTML = ''; // Clear existing content

    if (clipboard.files && clipboard.files.length > 0) {
      // Create card structure
      const card = document.createElement('div');
      card.className = 'card mb-3';

      const cardBody = document.createElement('div');
      cardBody.className = 'card-body';

      const closeButton = document.createElement('button');
      closeButton.id = 'clipboard-clear';
      closeButton.type = 'button';
      closeButton.className = 'btn-close';
      closeButton.setAttribute('data-bs-dismiss', 'alert');
      closeButton.setAttribute('aria-label', 'Close');
      cardBody.appendChild(closeButton);

      const description = document.createElement('p');
      description.className = 'mt-4';
      const operation = clipboard.copyLinkOnly ? 'Copy the symbolic link' : 'Copy or move the files below';
      const source = document.createElement('code');
      source.textContent = clipboard.from;
      description.append(operation + ' from ', source, ' to the current directory:');
      cardBody.appendChild(description);

      card.appendChild(cardBody);

      // Create file list
      const listGroup = document.createElement('ul');
      listGroup.className = 'list-group list-group-horizontal flex-wrap';

      clipboard.files.forEach((file) => {
        const listItem = document.createElement('li');
        listItem.className = 'list-group-item border-0';

        const icon = document.createElement('span');
        const typeLabel = file.directory ? 'directory' : 'file';
        icon.title = typeLabel;
        icon.className = file.directory
          ? 'fa fa-folder color-gold'
          : 'fa fa-file color-lightgrey';
        icon.setAttribute('aria-hidden', 'true');
        listItem.appendChild(icon);

        const srOnly = document.createElement('span');
        srOnly.className = 'sr-only';
        srOnly.textContent = typeLabel;
        listItem.appendChild(srOnly);

        const fileName = document.createTextNode(` ${file.name}`);
        listItem.appendChild(fileName);

        listGroup.appendChild(listItem);
      });

      card.appendChild(listGroup);

      // Create action buttons
      const actionsBody = document.createElement('div');
      actionsBody.className = 'card-body';

      const copyButton = document.createElement('button');
      copyButton.id = 'clipboard-copy-to-dir';
      copyButton.className = 'btn btn-primary';
      copyButton.textContent = 'Copy';
      actionsBody.appendChild(copyButton);

      const moveButton = document.createElement('button');
      moveButton.id = 'clipboard-move-to-dir';
      moveButton.className = 'btn btn-danger float-end';
      moveButton.textContent = 'Move';
      if (!clipboard.copyLinkOnly) actionsBody.appendChild(moveButton);

      card.appendChild(actionsBody);

      clipboardContainer.appendChild(card);

      // Attach event listeners
      this.addClipboardEventListeners();
    }
  }

  addClipboardEventListeners() {
    const clearButton = document.getElementById('clipboard-clear');
    if (clearButton) {
      clearButton.addEventListener('click', () => {
        this.clearClipboard();
        this.updateViewForClipboard();
      });
    }

    const moveButton = document.getElementById('clipboard-move-to-dir');
    if (moveButton) {
      moveButton.addEventListener('click', () => {
        const clipboard = JSON.parse(localStorage.getItem('filesClipboard') || 'null');
        if (clipboard) {
          clipboard.to = history.state.currentDirectory;
          clipboard.to_fs = history.state.currentFilesystem;

          if (clipboard.copyLinkOnly) return;
          if (clipboard.from === clipboard.to) {
            this.clearClipboard();
            this.updateViewForClipboard();
          } else {
            const files = {};
            clipboard.files.forEach((file) => {
              files[`${clipboard.from}/${file.name}`] = `${history.state.currentDirectory}/${file.name}`;
            });

            const eventData = {
              files: files,
              token: csrfToken(),
              from_fs: clipboard.from_fs,
              to_fs: clipboard.to_fs,
            };

            $(CONTENTID).trigger(FILEOPS_EVENTNAME.moveFile, eventData);
          }
        } else {
          console.error('Files clipboard is empty');
        }
      });
    }

    const copyButton = document.getElementById('clipboard-copy-to-dir');
    if (copyButton) {
      copyButton.addEventListener('click', () => {
        const clipboard = JSON.parse(localStorage.getItem('filesClipboard') || 'null');
        if (clipboard) {
          clipboard.to = history.state.currentDirectory;
          clipboard.to_fs = history.state.currentFilesystem;
          if (clipboard.copyLinkOnly && (clipboard.from_fs !== 'fs' || clipboard.to_fs !== 'fs')) {
            OODAlertError('Broken symbolic links can only be copied between local directories.');
            return;
          }

          const files = {};
          clipboard.files.forEach((file) => {
            files[`${clipboard.from}/${file.name}`] = `${clipboard.to}/${file.name}`;
          });

          const eventData = {
            files: files,
            token: csrfToken(),
            from_fs: clipboard.from_fs,
            to_fs: clipboard.to_fs,
          };

          $(CONTENTID).trigger(FILEOPS_EVENTNAME.copyFile, eventData);
        } else {
          console.error('Files clipboard is empty');
        }
      });
    }
  }
}