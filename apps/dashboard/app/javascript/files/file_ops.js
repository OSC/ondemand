import {CONTENTID, EVENTNAME as DATATABLE_EVENTNAME} from './data_table.js';
import {EVENTNAME as CLIPBOARD_EVENTNAME} from './clip_board.js';
import {EVENTNAME as SWAL_EVENTNAME} from './sweet_alert.js';
import _ from 'lodash';
import { transfersPath, csrfToken } from '../config.js';
import { OODAlertError } from '../alert';

export {EVENTNAME};

const EVENTNAME = {
  changeDirectory: 'changeDirectory',
  changeDirectoryPrompt: 'changeDirectoryPrompt',
  copyFile: 'copyFile',
  createFile: 'createFile',
  createDirectory: 'createDirectory',
  deleteFile: 'deleteFile',
  deletePrompt: 'deletePrompt',
  download: 'download',
  moveFile: 'moveFile',
  newFile: 'newFile',
  newFilePrompt: 'newFilePrompt',
  newDirectoryPrompt: 'newDirectoryPrompt',
  newDirectory: 'newDirectory',
  renameFile: 'renameFile',
  renameFilePrompt: 'renameFilePrompt',
  addFavorite: 'addFavorite',
  renameFavoritePrompt: 'renameFavoritePrompt',
  renameFavorite: 'renameFavorite'
}


let fileOps = null;
export {fileOps};

jQuery(function() {
  fileOps = new FileOps();  

  $('#directory-contents tbody, #path-breadcrumbs, #favorites').on('click', 'a.d', function(event){
    if(fileOps.clickEventIsSignificant(event)){
      event.preventDefault();
      event.cancelBubble = true;
      if(event.stopPropagation) event.stopPropagation();

      const eventData = {
        'path': this.getAttribute("href"),
      };
  
      $(CONTENTID).trigger(DATATABLE_EVENTNAME.goto, eventData);
  
    }
  });

  $('#directory-contents tbody').on('click', 'tr td:first-child input[type=checkbox]', function (e) {
    if (this.dataset['dlUrl'] == 'undefined' && this.checked) {
      $("#download-btn").attr('disabled', true);
    } else if ($("input[data-dl-url='undefined']:checked" ).length == 0) {
      $("#download-btn").attr('disabled', false);
    }
  });
  
  $('#directory-contents tbody').on('dblclick', 'tr td:not(:first-child)', function(){
    // handle double-click
    let a = this.parentElement.querySelector('a');
    if(a.classList.contains('d')) {
      const eventData = {
        'path': a.getAttribute("href"),
      };
  
      $(CONTENTID).trigger(DATATABLE_EVENTNAME.goto, eventData);
    }
  });

  $('#directory-contents tbody').on('click', '.download-file', function(e){
    e.preventDefault();

    const table = $(CONTENTID).DataTable();
    const row = e.currentTarget.dataset.rowIndex;

    const eventData = {
      selection:  table.rows(row).data()
    };

    $(CONTENTID).trigger(EVENTNAME.download, eventData);
  });

  $("#refresh-btn").on("click", function () {
    $(CONTENTID).trigger(DATATABLE_EVENTNAME.reloadTable);
  });

  $(document).on('click', '.transfers-status .cancel-transfer', function (event) {
    fileOps.cancelTransfer(event.currentTarget);
  });

  $("#new-file-btn").on("click", function () {
    $(CONTENTID).trigger(EVENTNAME.newFilePrompt);
  });

  $("#new-dir-btn").on("click", function () {
      $(CONTENTID).trigger(EVENTNAME.newDirectoryPrompt);
  });

  $("#download-btn").on("click", function () {
    let table = $(CONTENTID).DataTable();
    let selection = table.rows({ selected: true }).data();
    const eventData = {
        selection: selection
    };

    $(CONTENTID).trigger(EVENTNAME.download, eventData);

  });

  $("#delete-btn").on("click", function () {

    let table = $(CONTENTID).DataTable();
    let files = table.rows({ selected: true }).data().toArray().map((f) => f.name);
    const eventData = {
        files: files
    };

    $(CONTENTID).trigger(EVENTNAME.deletePrompt, eventData);

  });

  $(document).on("click", '#goto-btn', function () {
      $(CONTENTID).trigger(EVENTNAME.changeDirectoryPrompt);
  });

  $(document).on('click', '.rename-file', function (e) {
    e.preventDefault();
    let table = $(CONTENTID).DataTable();
    let rowId = e.currentTarget.dataset.rowIndex;
    let row = table.row(rowId).data();
    const fileName = row.name;

    const eventData = {
        file: fileName,
    };
    
    $(CONTENTID).trigger(EVENTNAME.renameFilePrompt, eventData);
  });

  $(document).on('click', '.delete-file', function (e) {
    e.preventDefault();
    let table = $(CONTENTID).DataTable();
    let rowId = e.currentTarget.dataset.rowIndex;
    let row = table.row(rowId).data();
    const fileName = row.name;

    const eventData = {
        files: [fileName]
    };

    $(CONTENTID).trigger(EVENTNAME.deletePrompt, eventData);
  });

  $(document).on('click', '.add-favorite', function (e) {
    e.preventDefault();
    let table = $(CONTENTID).DataTable();
    let rowId = e.currentTarget.dataset.rowIndex;
    let row = table.row(rowId).data();
    const fileName = row.name;

    const eventData = {
      file: fileName
    }

    $(CONTENTID).trigger(EVENTNAME.addFavorite, eventData);
  }); 

  $(document).on('click', '.rename-favorite', function (e) {
    e.preventDefault();
    const clicked = e.currentTarget;
    const path = clicked.dataset.favoritePath;
    const parent = $(clicked).closest('.input-group');
    const link = parent.find('.nav-link');
    const oldName = link.text().trim();

    const eventData = {
      name: oldName,
      path: path
    }

    $(CONTENTID).trigger(EVENTNAME.renameFavoritePrompt, eventData);
  });

  $(CONTENTID).on(EVENTNAME.newFilePrompt, function () {
    fileOps.newFilePrompt();
  });

  $(CONTENTID).on(EVENTNAME.newDirectoryPrompt, function () {
    fileOps.newDirectoryPrompt();
  });

  $(CONTENTID).on(EVENTNAME.renameFilePrompt, function (e, options) {
    fileOps.renameFilePrompt(options.file);
  });

  $(CONTENTID).on(EVENTNAME.renameFile, function (e, options) {
    fileOps.renameFile(options.files, options.result.value);
  });

  $(CONTENTID).on(EVENTNAME.createFile, function (e, options) {
    fileOps.newFile(options.result.value);
  });

  $(CONTENTID).on(EVENTNAME.createDirectory, function (e, options) {
    fileOps.newDirectory(options.result.value);
  });

  $(CONTENTID).on(EVENTNAME.download, function (e, options) {
    if(options.selection.length == 0) {
      OODAlertError('Select a file, files, or directory to download. You have selected none.');
    } else {
      fileOps.download(options.selection);
    }
  });

  $(CONTENTID).on(EVENTNAME.deletePrompt, function (e, options) {
    if(options.files.length == 0) {
      OODAlertError('Select a file, files, or directory to delete. You have selected none.');
    } else {
      fileOps.deletePrompt(options.files);
    }
  });

  $(CONTENTID).on(EVENTNAME.deleteFile, function (e, options) {    
    fileOps.delete(options.files, options.from_fs);
  });

  $(CONTENTID).on(EVENTNAME.moveFile, function (e, options) {
    fileOps.move(options.files, options.token, options.from_fs, options.to_fs);
  });

  $(CONTENTID).on(EVENTNAME.copyFile, function (e, options) {
    fileOps.copy(options.files, options.token, options.from_fs, options.to_fs);
  });

  $(CONTENTID).on(EVENTNAME.changeDirectoryPrompt, function () {
    fileOps.changeDirectoryPrompt();
  });

  $(CONTENTID).on(EVENTNAME.changeDirectory, function (e, options) {
    fileOps.changeDirectory(options.result.value);
  });

  $(CONTENTID).on(EVENTNAME.addFavorite, function (e, options) {
    fileOps.addFavorite(options.file);
  });

  $(CONTENTID).on(EVENTNAME.renameFavoritePrompt, function (e, options) {
    fileOps.renameFavoritePrompt(options);
  });

  $(CONTENTID).on(EVENTNAME.renameFavorite, function (e, options) {
    fileOps.renameFavorite(options.path, options.result.value);
  });
});

class FileOps {
  _timeout = 2000;
  _failures = 0;
  // this seems to not be used anywhere?
  _filesPath = history.state.currentFilesPath;

  constructor() {
  }

  clickEventIsSignificant(event) {
    return !(
      // (event.target && (event.target as any).isContentEditable)
         event.defaultPrevented
      || event.which > 1
      || event.altKey
      || event.ctrlKey
      || event.metaKey
      || event.shiftKey
    )
  }

  changeDirectory(path) {
    const eventData = {
      'path': history.state.currentFilesPath + path,
    };

    $(CONTENTID).trigger(DATATABLE_EVENTNAME.goto, eventData);

  }

  changeDirectoryPrompt() {
    const eventData = {
      action: 'changeDirectory',
      'inputOptions': {
        title: 'Change Directory',
        input: 'text',
        inputLabel: 'Path',
        inputValue:  history.state.currentDirectory,
        inputAttributes: {
          spellcheck: 'false',
        },
        showCancelButton: true,
        inputValidator: (value) => {
          if (! value || ! value.startsWith('/')) {
            // TODO: validate filenames against listing
            return 'Provide an absolute pathname'
          }
        }
      }
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showInput, eventData);

  }

  deletePrompt(files) {
    const eventData = {
      action: EVENTNAME.deleteFile,
      files: files,
      'inputOptions': {
        title: files.length == 1 ? `Delete ${files[0]}?` : `Delete ${files.length} selected files?`,
        text: 'Are you sure you want to delete the files: ' + files.join(', '),
        showCancelButton: true,
      }
    };
    if (confirm(eventData.inputOptions.text)) {
      $(CONTENTID).trigger(eventData.action, eventData);
    }
  }

  
  removeFiles(files) {
    this.transferFiles(files, "rm", "remove files", history.state.currentFilesystem)
  } 

  renameFile(fileName, newFileName) {
    let files = {};
    files[`${history.state.currentDirectory}/${fileName}`] = `${history.state.currentDirectory}/${newFileName}`;
    this.transferFiles(files, "mv", "rename file", history.state.currentFilesystem, history.state.currentFilesystem)
  }

  renameFilePrompt(fileName) {
    const eventData = {
      action: EVENTNAME.renameFile,
      files: fileName,
      'inputOptions': {
        title: 'Rename',
        input: 'text',
        inputLabel: 'Filename',
        inputValue: fileName,
        inputAttributes: {
          spellcheck: 'false',
        },
        showCancelButton: true,
        inputValidator: (value) => {
          if (! value) {
            // TODO: validate filenames against listing
            return 'Provide a filename to rename this to';
          } else if (value.includes('/') || value.includes('..')) {
           return 'Filename cannot include / or ..';
          }
        }
      }
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showInput, eventData);

  }



  newFilePrompt() {

    const eventData = {
      action: EVENTNAME.createFile,
      'inputOptions': {
        title: 'New File',
        input: 'text',
        inputLabel: 'Filename',
        showCancelButton: true,
        inputValidator: (value) => {
          if (!value) {
            // TODO: validate filenames against listing
            return 'Provide a non-empty filename.'
          }
          else if (value.includes("/")) {
            // TODO: validate filenames against listing
            return 'Illegal character (/) not allowed in filename.'
          }
        }
      }
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showInput, eventData);

  }

  newFile(filename) {
    let myFileOp = new FileOps();
    fetch(`${history.state.currentDirectoryUrl}/${encodeURIComponent(filename)}?touch=true`, { method: 'put', headers: { 'X-CSRF-Token': csrfToken() } })
      .then(response => this.dataFromJsonResponse(response))
      .then(function () {
        myFileOp.reloadTable();
      })
      .catch(function (e) {
        OODAlertError(`Error occurred when attempting to create new file: ${e.message}`);
      });
  }

  newDirectoryPrompt() {

    const eventData = {
      action: EVENTNAME.createDirectory,
      'inputOptions': {
        title: 'New Directory',
        input: 'text',
        inputLabel: 'Directory name',
        showCancelButton: true,
        inputValidator: (value) => {
          if (!value || value.includes("/")) {
            // TODO: validate filenames against listing
            return 'Provide a directory name that does not have / in it'
          }
        }
      }
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showInput, eventData);

  }

  newDirectory(filename) {
    let myFileOp = new FileOps();
    fetch(`${history.state.currentDirectoryUrl}/${encodeURIComponent(filename)}?dir=true`, {method: 'put', headers: { 'X-CSRF-Token': csrfToken() }})
      .then(response => this.dataFromJsonResponse(response))
      .then(function () {
        myFileOp.reloadTable();
      })
      .catch(function (e) {
        OODAlertError(`Error occurred when attempting to create new directory: ${e.message}`);
      });
  }

  download(selection) {
    selection.toArray().forEach( (f) => {
      if(f.type == 'd') {
        this.downloadDirectory(f);
      } else if (f.type == 'f') {
        this.downloadFile(f);
      }
    });
  }

  downloadDirectory(file) {
    const canDownloadReq = `${history.state.currentDirectoryUrl}/${encodeURIComponent(file.name)}?can_download=${Date.now().toString()}`;

    this.showSwalLoading('preparing to download directory: ' + file.name);
  
    fetch(canDownloadReq, {
        method: 'GET',
        headers: {
          'X-CSRF-Token': csrfToken(),
          'Accept': 'application/json'
        }
      })
      .then(response => this.dataFromJsonResponse(response))
      .then(data => {
        if (data.can_download) {
          this.doneLoading();
          this.downloadFile(file)
        } else {
          this.doneLoading();
          OODAlertError(`Error while downloading: ${data.error_message}`);
        }
      })
      .catch(e => {
        this.doneLoading();
        OODAlertError(`Error while downloading: ${e.message}`);
      })
  }
  
 
  downloadFile(file) {
    // creating the temporary iframe is exactly what the CloudCmd does
    // so this just repeats the status quo
  
    let baseUrl = `${history.state.currentDirectoryUrl}/${encodeURIComponent(file.name)}`,
        downloadUrl = `${baseUrl}?download=${Date.now().toString()}`,
        iframe = document.createElement('iframe'),
        TIME = 30 * 1000;
  
    iframe.setAttribute('class', 'd-none');
    iframe.setAttribute('src', downloadUrl);
    iframe.onload = () => {
      const finalUrl = iframe.contentWindow.location.href;
      if (finalUrl !== downloadUrl) {
        window.location.href = baseUrl;
		document.body.removeChild(iframe);
      }
    };

    document.body.appendChild(iframe);
  
    setTimeout(function() {
      document.body.removeChild(iframe);
    }, TIME);
  }

  jsonRequestOptions(method, body = null) {
    let basicOpts = {
      method: method,
      headers: {
        'X-CSRF-Token': csrfToken(),
        'Accept': 'application/json'
      },
      mode: 'same-origin'
    };
    if (body) {
      basicOpts.body = body;
    }
    return basicOpts;
  }
  
  dataFromJsonResponse(response, { transfer = false } = {}) {
    return new Promise((resolve, reject) => {
        const isJSON = response.headers.get('content-type')?.includes('application/json');
        Promise.resolve(response)
            .then(response => isJSON ? Promise.resolve(response) : Promise.reject(new Error(response.statusText)))
            .then(response => response.json())
            .then(data => {
              // A queued batch can report an item error while other items are succeeding.
              if (data.error_message && !(transfer && typeof data.completed === 'boolean')) {
                reject(new Error(data.error_message));
              } else {
                resolve(data);
              }
            })
            .catch((e) => reject(e))
    });
  }

  sharedFavoriteRequest(formData, action) {
    fetch(history.state.currentFavoritesPath, this.jsonRequestOptions('post', formData))
      .then(response => this.dataFromJsonResponse(response))
      .then(function() {
        window.location.reload();
      })
      .catch(e => {
        this.doneLoading();
        OODAlertError(`Error occurred when attempting to ${action} file favorite: ${e.message}`);
        console.error(e);
      });
  }
   
  addFavorite(file) {
    const formData = new FormData();
    formData.append('user_customization[add_files_favorite]', [history.state.currentDirectory, file].join('/'));
    this.showSwalLoading('Adding favorite path');
    this.sharedFavoriteRequest(formData, 'add');
  }

  renameFavoritePrompt(options) {
    const eventData = {
      action: EVENTNAME.renameFavorite,
      path: options.path,
      'inputOptions': {
        title: `Rename favorite ${options.path}`,
        input: 'text',
        inputLabel: 'Name',
        inputValue: options.name,
        inputAttributes: {
          spellcheck: 'false',
        },
        showCancelButton: true,
      }
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showInput, eventData);
  }

  renameFavorite(path, name) {
    const formData = new FormData();
    formData.append('user_customization[rename_files_favorite]', JSON.stringify({ path: path, name: name }));
    this.showSwalLoading('Renaming favorite path');
    this.sharedFavoriteRequest(formData, 'rename');
  }
  
  delete(files) {
    this.showSwalLoading('Deleting files...: ');

    this.removeFiles(files.map(f => [history.state.currentDirectory, f].join('/')), csrfToken() );
  }

  transferFiles(files, action, summary, from_fs, to_fs){

    this._failures = 0;

    this.showSwalLoading(_.startCase(summary));
  
    return fetch(transfersPath(), {
      method: 'post',
      body: JSON.stringify({
        command: action,
        files: files,
        from_fs: from_fs,
        to_fs: to_fs,
      }),
      headers: { 'X-CSRF-Token': csrfToken() }
    })
    .then(response => this.dataFromJsonResponse(response, { transfer: true }))
    .then(data => {
      if (!data.completed) {
        this.reportTransfer(data);
      } else if (data.error_message) {
        if (data.id) {
          this.findAndUpdateTransferStatus(data);
        } else {
          OODAlertError(data.error_message);
        }
      }

      if (action == 'mv' || action == 'cp') {
        this.clearClipboard();
        this.updateClipboard();
      }
      this.doneLoading();
      if (data.completed && this.transferAffectsCurrentDirectory(data)) {
        this.reloadTable();
      }
    })
    .catch(e => {
      this.doneLoading();
      OODAlertError(`Error occurred when attempting to ${summary}: ${e.message}`);
    })
  }
  
  findAndUpdateTransferStatus(data) {
    let id = `#${data.id}`;
  
    if($(id).length){
      $(id).replaceWith(this.reportTransferTemplate(data));
    } else{
      $('.transfers-status').append(this.reportTransferTemplate(data));
    }
  }
  
  fadeOutTransferStatus(data){
    let id = `#${data.id}`;
    $(id).fadeOut(4000);
  }

  async cancelTransfer(button) {
    button.disabled = true;
    try {
      const response = await fetch(button.dataset.cancelUrl, this.jsonRequestOptions('DELETE'));
      if (!response.ok) {
        throw new Error(response.statusText);
      }
    } catch (error) {
      button.disabled = false;
      OODAlertError(`Could not cancel the transfer: ${error.message}`);
    }
  }

  reportTransferTemplate(data) {
    let html = '';
    
    if (data.completed) {
      if (data.error_summary) {
        html += `
          <div id="${data.id}" class="alert alert-danger alert-dismissible fade show" role="alert">
            <b><i class="fas fa-exclamation-triangle"></i> ${_.escape(data.error_summary)}</b>
            <button class="btn btn-outline-dark btn-sm ms-3 collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#${data.id}-error-report" aria-expanded="false" aria-controls="${data.id}-error-report">See details</button>
            <div id="${data.id}-error-report" class="collapse">
              <div class="mt-3 card">
                <pre class="card-body text-prewrap text-break">${_.escape(data.error_message)}</pre>
              </div>
             </div>
            <button type="button" class="btn-close" data-bs-dismiss="alert" aria-label="Close"></button>
          </div>
        `;
      } else {
        html += `
          <span class="text-${data.bootstrap_class}" id="${data.id}">
            <b><i class="fas ${data.fa_label}"></i> ${_.escape(data.summary)}</b>
          </span>
        `;
      }
    } else {
      const summary = data.cancellation_requested ? 'Canceling transfer…' : data.summary;
      const cancelButton = data.cancel_url ?
        `<button class="btn btn-outline-secondary btn-sm ms-2 cancel-transfer" type="button" data-cancel-url="${data.cancel_url}">Cancel</button>` :
        '';
      html += `
        <span class="text-${data.bootstrap_class}" id="${data.id}">
          <b><i class="fas ${data.fa_label}"></i> ${_.escape(summary)}</b>${cancelButton}
        </span>
      `;
    }
    
    return html;
  };
  
  transferAffectsCurrentDirectory(data) {
    const { currentDirectory, currentFilesystem } = history.state;
    if (data.affected_dirs) {
      return currentFilesystem === 'fs' && data.affected_dirs.includes(currentDirectory);
    }
    return data.target_dir === currentDirectory;
  }

  poll(data) {

    let that = this;

    $.getJSON(data.show_json_url, function (newdata) {
      that.findAndUpdateTransferStatus(newdata);

      if(newdata.completed) {
        if (that.transferAffectsCurrentDirectory(newdata)) {
          that.reloadTable();
        }
        if(! newdata.error_message) {
          // 3. fade out after 5 seconds
          that.fadeOutTransferStatus(newdata)
        }
      } else {
        // not completed yet, so poll again
        setTimeout(function() {
          that.poll(data);
        }, that._timeout);
      }
    }).fail(function() {
      if (that._failures >= 3) {
        OODAlertError('Operation may not have happened. Failed to retrieve file operation status.');
      } else {
        setTimeout(function(){
          that._failures++;
          that.poll(data);
        }, that._timeout);
      }
    });
  }
  

  reportTransfer(data) {
    // 1. add the transfer label
    this.findAndUpdateTransferStatus(data);
    this.poll(data);
  } 

  move(files, token, from_fs, to_fs) {
    this.transferFiles(files, 'mv', 'move files', from_fs, to_fs);
  }

  copy(files, token, from_fs, to_fs) {
    this.transferFiles(files, 'cp', 'copy files', from_fs, to_fs);
  }

  doneLoading() {
    $(CONTENTID).trigger(SWAL_EVENTNAME.closeSwal);
  }

  clearClipboard() {
    $(CONTENTID).trigger(CLIPBOARD_EVENTNAME.clearClipboard);
  }

  reloadTable(url) {
    const eventData = {
      'url': url,
    };

    $(CONTENTID).trigger(DATATABLE_EVENTNAME.reloadTable, eventData);
  }

  showSwalLoading(message) {
    const eventData = {
      'message': message,
    };

    $(CONTENTID).trigger(SWAL_EVENTNAME.showLoading, eventData);

  }

  updateClipboard() {
    $(CONTENTID).trigger(CLIPBOARD_EVENTNAME.updateClipboardView);
  }

}
