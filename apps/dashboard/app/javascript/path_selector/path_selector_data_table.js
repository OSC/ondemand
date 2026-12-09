import { OODAlertError } from '../alert';
import { ariaNotify, customizeTableHeaders, hide, show } from "../utils";

export class PathSelectorTable {
  _table = null;
  _currentListPath = undefined;
  _reloadRequestId = 0;

  // input data that should be passed into the constructor
  tableId             = undefined;
  filesPath           = undefined;
  breadcrumbId        = undefined;
  initialDirectory    = undefined;
  selectButtonId      = undefined;
  inputFieldId        = undefined;
  modalId             = undefined;
  showHidden          = undefined;
  showFiles           = undefined;
  filePattern         = undefined;

  constructor(options) {
      this.tableId             = options.tableId;
      this.filesPath           = options.filesPath;
      this.breadcrumbId        = options.breadcrumbId;
      this.initialDirectory    = options.initialDirectory;
      this.selectButtonId      = options.selectButtonId;
      this.inputFieldId        = options.inputFieldId;
      this.modalId             = options.modalId;
      this.showHidden          = options.showHidden === 'true';
      this.showFiles           = options.showFiles === 'true';
      this.filePattern         = options.filePattern;

      this.initDataTable();
      this.reloadTable(this.initialUrl());

      $(`#${this.tableId} tbody`).on('click', 'tr', (event) => { this.clickRow(event) });
      // A page can have more than one path selector, so look up the favorites and
      // warning inside this selector's modal rather than page-wide.
      $(`#${this.modalId} [data-favorites]`).on('click', 'a', (event) => { this.clickRow(event) });
      $(`#${this.breadcrumbId}`).on('click', 'li', (event) => { this.clickBreadcrumb(event) });
      $(`#${this.selectButtonId}`).on('click', (event) => { this.selectPath(event) });
  }

  initDataTable() {
    this._table = $(`#${this.tableId}`).DataTable({
      autoWidth: false,
      language: {
        search: 'Filter:',
      },
      order: [[0, "asc"], [1, "asc"]],
      rowId: 'id',
      paging: false,
      scrollCollapse: true,
      select: {
          style: 'os',
          className: 'selected',
          toggleable: true,
          // don't trigger select checkbox column as select
          // if you need to omit more columns, use a "selectable" class on the columns you want to support selection
          selector: 'td:not(:first-child)'
      },
      headerCallback: (thead, _data, _start, _end, _display) => {
        customizeTableHeaders(thead);
      },
      // https://datatables.net/reference/option/dom
      // dom: '', dataTables_info nowrap
      //
      // put breadcrumbs below filter!!!
      layout: {
        topStart: null,
        topEnd: 'search',
	bottomStart: null,
	bottomEnd: null
      },
      columns: [
        {
          data: 'type',
          render: (data, _type, _row, _meta) => data == 'd' ? '<span title="directory" class="fa fa-folder gold"><span class="visually-hidden">directory</span></span>' : '<span title="file" class="fa fa-file black"><span class="visually-hidden">file</span></span>'
        },
        {
            name: 'name',
            data: 'name',
            className: 'text-break',
            render: (data, _type, _row, _meta) => {
                const ele = document.createElement('span');
                ele.textContent = data;
                return ele.outerHTML;
            }

        }
      ],
      createdRow: function (row, data, _dataIndex) {
        row.classList.add('clickable');
        row.dataset['apiUrl'] = data.url;
        row.dataset['pathType'] = data.type;
      },
    });
  }

  async reloadTable(url) {
    const requestId = ++this._reloadRequestId;
    $(`#${this.selectButtonId}`).prop('disabled', true);

    try {
      $(this.tableWrapper()).hide();
      show(`${this.tableId}_spinner`);
      ariaNotify('Loading directory contents');
      const response = await fetch(url, { headers: { 'Accept': 'application/json' }, cache: 'no-store' });
      const data = await this.dataFromJsonResponse(response);
      if (requestId !== this._reloadRequestId) {
        return;
      }

      this._currentListPath = data.path;
      $(`#${this.breadcrumbId}`).html(data.path_selector_breadcrumbs_html);
      this._table.clear();
      this._table.rows.add(data.files);
      this.setLastVisited(data.path);
      this._table.draw();
      this.resetTable();
      ariaNotify('Directory loaded with ' + data.files.length + ' items');
    } catch (err) {
      if (requestId !== this._reloadRequestId) {
        return;
      }

      this.resetTable();
      if (err.message) {
        const msg = err.message;	    
        var prefix = '';
        if (msg.match('ALLOWLIST_PATH')) {
          prefix = 'Permission denied: ';
        }
        $(`#${this.modalId} [data-forbidden-warning]`).removeClass('d-none')
          .text(`${prefix}${msg}`)
          .trigger('focus');
      }
      console.log(err);
    } finally {
      if (requestId === this._reloadRequestId) {
        $(`#${this.selectButtonId}`).prop('disabled', false);
      }
    }
  }

  resetTable() {
    hide(`${this.tableId}_spinner`);
    $(this.tableWrapper()).show();
    $(`#${this.modalId} [data-forbidden-warning]`).addClass('d-none');
  }

  dataFromJsonResponse(response) {
    return new Promise((resolve, reject) => {
      Promise.resolve(response)
        .then(response => response.ok ? Promise.resolve(response) : Promise.reject(new Error(response.statusText)))
        .then(response => response.json())
        .then(data => this.filterFileResponse(data))
        .then(data => data.error_message ? Promise.reject(new Error(data.error_message)) : resolve(data))
        .catch((e) => reject(e))
    });
  }

  clickRow(event) {
    const row = $(event.target).closest('tr').get(0) || event.target;
    const url = row.dataset['apiUrl'];
    if (url === undefined) {
      return;
    }
    const pathType = row.dataset['pathType'];
    this.activateFavorite(row);

    // only reload table for directories. and correct last visited
    // if it's a file.
    if(pathType == 'f') {
      // Use JSON path + name instead of URL since URLs are encoded and can break filenames like + or #
      const $tr = $(event.target).closest('tr');
      const inMainTable = $tr.length && $tr.closest(`#${this.tableId}`).length > 0;
      const rowData = inMainTable ? this._table.row($tr).data() : null;
      let fsPath;
      if (this._currentListPath && rowData && rowData.name) {
        const base = this._currentListPath.replace(/\/$/, '');
        fsPath = `${base}/${rowData.name}`;
      } else {
        fsPath = url.replace(this.filesPath, '').replaceAll('//','/');
      }
      this.setLastVisited(fsPath, pathType);
    } else {
      this.reloadTable(url);
    }
  }

  activateFavorite(currentlyClicked) {
    $('li.active').each((_idx, ele) => {
      ele.classList.remove('active');
    });

    if(currentlyClicked.tagName == "LI") {
      currentlyClicked.classList.add('active');
    }
  }

  clickBreadcrumb(event) {
    const path = event.target.id || undefined;
    if (path === undefined) {
      return;
    }
    this.activateFavorite(event.target);
    this.reloadTable(path);
  }

  selectPath(_event) {
    const last = this.getLastVisited();
    const inputField = document.getElementById(this.inputFieldId);
    inputField.value = last.path;
    inputField.dispatchEvent(new Event('input', { bubbles: true }));
    $(`#${this.modalId}`).modal('hide');
  }

  storageKey() {
    const underscore_path = window.location.pathname.replaceAll('/', '_');
    return `${this.tableId}${underscore_path}_last_visited`;
  }

  tableWrapper() {
    return `#${this.tableId}_wrapper`;
  }

  // note that this is storing the file system path, not the path of the URL 
  // i.e., '/home/annie' not '/pun/sys/dashboard/files/fs/home/annie'
  getLastVisited() {
    const lastVisited = localStorage.getItem(this.storageKey());
    if(lastVisited === null) {
      return { path: this.initialDirectory, type: 'd' };
    } else {
      return JSON.parse(lastVisited);
    }
  }

  setLastVisited(path, pathType = 'd') {
    const item = { path: decodeURI(path), type: pathType };
    if(path) {
      localStorage.setItem(this.storageKey(), JSON.stringify(item));
    }
  }

  initialUrl() {
    const last = this.getLastVisited();
    let path = undefined;

    // if the last visisted was a file, then set the initial
    // url to the file's directory.
    if(last.type == 'f') {
      path = last.path.split('/').slice(0, -1).join('/');
    } else {
      path = last.path;
    }

    if(path.startsWith('/')) {
      return `${this.filesPath}${path}`;
    } else {
      return `${this.filesPath}/${path}`;
    }
  }

  // filter the response from the files API to remove things like hidden files/directories
  filterFileResponse(data) {
    let regex = undefined

    try {
      if (this.filePattern !== undefined) {
        regex = RegExp(this.filePattern);
      }
    } catch {
      OODAlertError("The regular expression provided for this path selector did not compile");
    }

    const filteredFiles = data.files.filter((file) => {
      const isHidden = file.name.startsWith('.');
      const isFile = file.type == "f";

      if(isHidden && isFile) {
        return this.showHidden && this.showFiles;
      } else if(isHidden) {
        return this.showHidden;
      } else if(isFile) {
        return this.filteredByFilename(file, regex);
      } else {
        return true;
      }
    });

    data.files = filteredFiles;
    return data;
  }

  filteredByFilename(file, regex) {
    if (regex !== undefined) {
      if (file.name.match(regex)) {
        return this.showFiles;
      } else {
        return false;
      }
    }
    else {
      return this.showFiles;
    }
  }
}
