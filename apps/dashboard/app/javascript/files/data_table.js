import {EVENTNAME as SWAL_EVENTNAME} from './sweet_alert.js';
import { getGlobusLink, updateGlobusLink } from './globus.js';
import { downloadEnabled } from '../config.js';
export { CONTENTID, EVENTNAME };
import { OODAlertError } from '../alert.js';
import { toHumanSize, ariaNotify, customizeTableHeaders } from '../utils.js';

const EVENTNAME = {
    getJsonResponse: 'getJsonResponse',
    reloadTable: 'reloadTable',
    transferCompleted: 'transferCompleted',
    goto: 'goto',
};

const CONTENTID = '#directory-contents';
const SPINNERID = '#tloading_spinner';

let table = null;

jQuery(function () {
    table = new DataTable();

    /* END BUTTON ACTIONS */

    /* TABLE ACTIONS */
    
    window.onpopstate = function(event) {
      table.restoreHistoryEntry();
    };

    $(CONTENTID).on(EVENTNAME.reloadTable, function (e, options) {
        let url = $.isEmptyObject(options) ? '' : options.url;
        table.reloadTable(url);
    });

    $(CONTENTID).on(EVENTNAME.transferCompleted, (_event, transfer) => {
        table.refreshAfterTransfer(transfer);
    });

    $(CONTENTID).on(EVENTNAME.getJsonResponse, function (e, options) {
        table.dataFromJsonResponse(options.response);
    });

    $(CONTENTID).on(EVENTNAME.goto, function (e, options) {
        table.goto(options.path)
    });

    $('#show-dotfiles').on('change', function() {
        table.setShowDotFiles(this.checked);
        table.updateDotFileVisibility();
    });
    $('#show-dotfiles').on('keypress', function(event) {
        if (event.which === 13) {
          this.checked = !this.checked;
          this.dispatchEvent(new Event('change'));
        }
    });

    $('#show-owner-mode').on('change', function() {
        table.setShowOwnerMode(this.checked);
        table.updateShowOwnerModeVisibility();
    });
    $('#show-owner-mode').on('keypress', function(event) {
        if (event.which === 13) {
          this.checked = !this.checked;
          this.dispatchEvent(new Event('change'));
        }
    });

    $('#select_all').on('click', function() {
        if ($(this).is(":checked")) {
            table.getTable().rows({ search: 'applied' }).select();
        } else {
            table.getTable().rows().deselect();
        }
    });
    $('#select_all').on('keypress', function(event) {
        if (event.which === 13) {
          this.checked = !this.checked;
          this.dispatchEvent(new Event('click'));
        }
    });

    /* END TABLE ACTIONS */

    /* DATATABLE LISTENERS */
    // prepend show dotfiles checkbox to search box

    table.getTable().on('draw.dtSelect.dt select.dtSelect.dt deselect.dtSelect.dt info.dt', function () {
        table.updateDatatablesStatus();
    });

    // if only 1 selected item, do not allow to de-select
    table.getTable().on('user-select', function (e, dt, type, cell, originalEvent) {
        var selected_rows = dt.rows({ selected: true });

        if (originalEvent.target.closest('.actions-btn-group')) {
            // dont do user select event when opening or working with actions btn dropdown
            e.preventDefault();
        }
        else if (selected_rows.count() == 1 && cell.index().row == selected_rows.indexes()[0]) {
            // dont do user select because already selected
            e.preventDefault();
        }
        else {
            // row need to find the checkbox to give it the focus
            cell.node().closest('tr').querySelector('input[type=checkbox]').focus();
        }
    });

    table.getTable().on('deselect', function (e, dt, type, indexes) {
        dt.rows(indexes).nodes().toArray().forEach(e => $(e).find('input[type=checkbox]').prop('checked', false));
    });

    table.getTable().on('select', function (e, dt, type, indexes) {
        dt.rows(indexes).nodes().toArray().forEach(e => $(e).find('input[type=checkbox]').prop('checked', true));
    });

    $('#directory-contents tbody').on('click', 'tr td:first-child input[type=checkbox]', function () {
        // input checkbox checked or not

        if ($(this).is(':checked')) {
            // select row
            table.getTable().row(this.closest('tr')).select();
        }
        else {
            // deselect row
            table.getTable().row(this.closest('tr')).deselect();
        }

        this.focus();
    });

    $('#directory-contents tbody').on('keydown', 'input, a', function (e) {
        if (e.key == "ArrowDown") {
            e.preventDefault();

            let tr = $(this.closest('tr')).nextAll('tr').has('input[type=checkbox]:enabled').get(0);
            if (tr) {
                tr.querySelector('input[type=checkbox]').focus();

                // deselect if not holding shift key to work
                // like native file browsers
                if (!e.shiftKey) {
                    table.getTable().rows().deselect();
                }

                // select if moving down
                table.getTable().row(tr).select();
            }
        }
        else if (e.key == "ArrowUp") {
            e.preventDefault();

            let tr = $(this.closest('tr')).prevAll('tr').has('input[type=checkbox]:enabled').get(0);
            if (tr) {
                tr.querySelector('input[type=checkbox]').focus();

                // deselect if not holding shift key to work
                // like native file browsers
                if (!e.shiftKey) {
                    table.getTable().rows().deselect();
                }

                // select if moving up
                table.getTable().row(tr).select();
            }
        }
    });

    $.fn.dataTable.ext.search.push(
        function (settings, data, dataIndex) {
            return table.getShowDotFiles() || !data[2].startsWith('.');
        }
    )

    /* END DATATABLE LISTENERS */
});

class DataTable {
    _table = null;
    _listingRequest = null;
    _navigation = null;

    constructor() {
        this.loadDataTable();
        this.reloadTable();
    }

    getTable() {
        return this._table;
    }

    loadDataTable() {
        this._table = $(CONTENTID).on('xhr.dt', function (e, settings, json, xhr) {
            // new ajax request for new data so update date/time
            // if(json && json.time){
            if (json && json.time) {
                history.replaceState(_.merge({}, history.state, { currentDirectoryUpdatedAt: json.time }), null);
            }
        }).DataTable({
            autoWidth: false,
            language: {
                search: 'Filter:',
                infoFiltered: ""
            },
            order: [[1, "asc"], [2, "asc"]],
            rowId: 'id',
            paging: false,
            scrollCollapse: true,
            select: {
                style: 'os',
                className: 'selected',
                toggleable: true,
                // don't trigger select checkbox column as select
                // if you need to omit more columns, use a "selectable" class on the columns you want to support selection
                selector: 'td:not(:first-child)',
                selectable: row => !row.dangling_symlink
            },
            headerCallback: (thead, _data, _start, _end, _display) => {
                customizeTableHeaders(thead);
            },
            layout: {
                top1Start: {
                    div: {
                        className: 'transfers-status'
                    }
                },
                topStart: 'info',
                topEnd: 'search',
                bottomStart: null,
                bottomEnd: null
            },
            columns: [
                {
                    data: null,
                    orderable: false,
                    defaultContent: '<input type="checkbox">',
                    render: (data, type, row, meta) => {
                        if (row.dangling_symlink) {
                            return '<input type="checkbox" class="file-select" aria-label="Select row" disabled>';
                        }
                        return `<input type='checkbox' class='file-select' data-dl-url='${row.download_url}' aria-label="Select row">`;
                    }
                },
                {
                    data: 'type',
                    render: (data, type, row) => {
                        if (row.dangling_symlink) {
                            return '<span title="Broken symbolic link" class="fa fa-unlink"><span class="sr-only">Broken symbolic link</span></span>';
                        }
                        return data == 'd' ? '<span title="directory" class="fa fa-folder" style="color: gold"><span class="sr-only">directory</span></span>' : '<span title="file" class="fa fa-file" style="color: lightgrey"><span class="sr-only">file</span></span>';
                    }
                },
                { name: 'name', data: 'name', className: 'text-break', render: (data, type, row, meta) => this.renderNameColumn(data, type, row, meta) }, // name
                { name: 'actions', orderable: false, searchable: false, data: null, render: (data, type, row, meta) => this.actionsBtnTemplate({ row_index: meta.row, file: row.type != 'd', data: row }) },
                {
                    data: 'size',
                    render: (data, type, row, meta) => {
                        return type == "display" ? toHumanSize(row.size) : data;
                    }
                }, // human_size
                {
                    data: 'modified_at', render: (data, type, row, meta) => {
                        if (type == "display") {
                            let date = new Date(data * 1000)

                            // Return formatted date "3/23/2021 10:52:28 AM EDT"
                            return isNaN(data) ? 'Invalid Date' : `${date.toLocaleDateString()} ${date.toLocaleTimeString(undefined, { timeZoneName: 'short' })}`
                        }
                        else {
                            return data;
                        }
                    }
                }, // modified_at
                { name: 'owner', data: 'owner', visible: this.getShowOwnerMode() }, // owner
                {
                    name: 'mode', data: 'mode', visible: this.getShowOwnerMode(), render: (data, type, row, meta) => {

                        // mode after base conversion is a string such as "100755"
                        let mode = data.toString(8)

                        // only care about the last 3 bits (755)
                        let chmodDisplay = mode.substring(mode.length - 3)

                        return chmodDisplay
                    }
                } // mode
            ]
        });

        $('div.dt-search').prepend(`<label style="margin-right: 20px" for="show-dotfiles"><input type="checkbox" id="show-dotfiles" class="vertical-align-middle" ${this.getShowDotFiles() ? 'checked' : ''}> Show Dotfiles</label>`)
        $('div.dt-search').prepend(`<label style="margin-right: 14px" for="show-owner-mode"><input type="checkbox" id="show-owner-mode" class="vertical-align-middle" ${this.getShowOwnerMode() ? 'checked' : ''}> Show Owner/Mode</label>`)

        this.updateShowOwnerModeVisibility();
        this.updateGlobus();
    }

    cleanHtml(html) {
        const parser = new DOMParser();
        const ele = parser.parseFromString(html, 'text/html');

        const imgs = ele.querySelectorAll('img');
        imgs.forEach(img => { img.parentElement.removeChild(img) });

        const scripts = ele.querySelectorAll('script');
        scripts.forEach(script => { script.parentElement.removeChild(script) });

        return ele.body.innerHTML;
    }

    refreshAfterTransfer(transfer) {
        // Until navigation commits, history still describes the previous directory.
        // Reload the pending URL rather than letting its older snapshot win.
        const { currentDirectory, currentFilesystem } = history.state;
        const affected = transfer.affected_dirs
            ? currentFilesystem === 'fs' && transfer.affected_dirs.includes(currentDirectory)
            : transfer.target_dir === currentDirectory;
        if (this._navigation || affected) {
            this.reloadTable();
        }
    }

    async reloadTable(url) {
        const navigation = this._navigation;
        // A refresh during navigation should load and commit the pending destination.
        const requestUrl = navigation?.url || url || history.state.currentDirectoryUrl;
        this._listingRequest?.abort();
        this._listingRequest = new AbortController();
        const { signal } = this._listingRequest;
        this.setLoading(true);

        try {
            const response = await fetch(requestUrl, {
                headers: { 'Accept': 'application/json' }, cache: 'no-store', signal
            });
            const data = await this.dataFromJsonResponse(response);
            if (signal.aborted) return;

            history.state.currentFilenames = Array.from(data.files, x => x.name);
            $('#shell-wrapper').replaceWith(this.cleanHtml(data.shell_dropdown_html));

            this._table.clear();
            this._table.rows.add(data.files);
            this._table.draw();

            $('#open-in-terminal-btn').attr('href', data.shell_url);
            $('#open-in-terminal-btn').removeClass('disabled');

            if ($('#select_all').is(':checked')) {
                $('#select_all').click();
            }

            $(`${CONTENTID}_caption`).text(`Contents of directory ${data.path}`);
            ariaNotify(`navigated to ${data.path}`);
            if (data.page_title) {
                document.title = data.page_title;
            }

            $('td input[type=checkbox]').on('keypress', function(event) {
                if (event.which === 13) {
                    this.checked = !this.checked;
                    this.dispatchEvent(new Event('change'));
                    if (this.checked) {
                        table.getTable().row(this.closest('tr')).select();
                    } else {
                        table.getTable().row(this.closest('tr')).deselect();
                    }
                }
            });

            // A plain refresh can also recover a failed history traversal.
            if (navigation || !$('#path-breadcrumbs').children().length) {
                this.finishNavigation(navigation || { pushState: false }, data);
            }
        } catch (e) {
            if (signal.aborted) return;

            OODAlertError(e.message);
            console.error(e);
            $('#open-in-terminal-btn').addClass('disabled');
        } finally {
            // Only the active request may clear pending navigation and hide the spinner.
            if (!signal.aborted) {
                this._listingRequest = null;
                this._navigation = null;
                this.setLoading(false);
            }
        }
    }

    setLoading(loading) {
        document.querySelector(SPINNERID).classList.toggle('d-none', !loading);
        document.querySelector(CONTENTID).classList.toggle('d-none', loading);
    }

    updateDotFileVisibility() {
        this.reloadTable();
    }

    updateGlobus() {
      if ($('#globus-link').length) {
        $('#globus-link').attr('href', getGlobusLink(history.state.currentDirectory));
        updateGlobusLink(history.state.currentDirectory, $('#globus-link'), $('#globus-wrapper'));
      }
    }

    updateShowOwnerModeVisibility() {
        let visible = this.getShowOwnerMode();

        this._table.column('owner:name').visible(visible);
        this._table.column('mode:name').visible(visible);

        // files.scss uses this class to adjust breakpoints for the extra columns
        $(CONTENTID).toggleClass('table-extended', visible);
    }


    setShowOwnerMode(visible) {
        localStorage.setItem('show-owner-mode', new Boolean(visible));
    }

    setShowDotFiles(visible) {
        localStorage.setItem('show-dotfiles', new Boolean(visible));
    }


    getShowDotFiles() {
        return localStorage.getItem('show-dotfiles') == 'true'
    }

    getShowOwnerMode() {
        return localStorage.getItem('show-owner-mode') == 'true'
    }

    dataFromJsonResponse(response) {
        return new Promise((resolve, reject) => {
            Promise.resolve(response)
                .then(response => response.ok ? Promise.resolve(response) : Promise.reject(new Error(response.statusText)))
                .then(response => {
                    const disposition = response.headers.get('content-disposition');
                    if(disposition === null) {
                        return response;
                    } else {
                        throw new Error("Cannot navigate to a file.");
                    }
                })
                .then(response => response.json())
                .then(data => data.error_message ? Promise.reject(new Error(data.error_message)) : resolve(data))
                .catch((e) => reject(e))
        });
    }

    renderNameColumn(data, type, row, meta) {
        let element = undefined;

        if(row.type == 'f' && (!downloadEnabled() || row.url === undefined || this.isInvalidURL(row.url))) {
            element = document.createElement('span');
        } else {
            element = document.createElement('a');
            if (row.type == 'd') {
				// This class makes directory links stay on the same page
                element.classList.add('d');
            }
            element.href = row.url;
        }

        // dataset.type is only used in testing.
        element.dataset.type = row.type;
        element.classList.add('name');
        element.textContent = data;

        return element.outerHTML;
    }

    isInvalidURL(urlString) {
        try {
          const url = new URL(urlString, window.location.origin);
          const protocol = url.protocol;
          return protocol === "javascript:" || protocol === "data:" || protocol === "vbscript:";
        } catch (error) {
          return true;
        }
      }

    // Shared template for actions dropdown items: <li><a class="dropdown-item ...">
    actionsDropdownItem(classes, rowIndex, html, href = '#') {
        const item = document.createElement('li');
        const link = document.createElement('a');
        link.href = href;
        link.classList.add(...classes, 'dropdown-item');
        link.setAttribute('data-row-index', rowIndex);
        link.innerHTML = html;
        item.appendChild(link);
        return item;
    }

    actionsDropdownDivider() {
        const item = document.createElement('li');
        item.classList.add('dropdown-divider', 'mt-4');
        return item;
    }

    actionsBtnTemplate(options) {
        // options: { row_index: meta.row,
        //            file: row.type != 'd',
        //            data: row }
        const rowIndex = options.row_index;
        const file = options.file;
        const data = options.data;

        // Create the button group container
        const btnGroup = document.createElement('div');
        btnGroup.classList.add('btn-group', 'actions-btn-group');

        // Create the button
        const button = document.createElement('button');
        button.type = 'button';
        button.classList.add('actions-btn', 'btn', 'btn-outline-dark', 'btn-sm', 'dropdown-toggle');
        button.setAttribute('data-bs-toggle', 'dropdown');
        button.setAttribute('aria-haspopup', 'true');
        button.setAttribute('aria-expanded', 'false');
        button.setAttribute('title', 'Actions');

        // Create the icon inside the button
        const icon = document.createElement('span');
        icon.classList.add('fa', 'fa-ellipsis-v');
        button.appendChild(icon);

        // Append the button to the button group
        btnGroup.appendChild(button);

        // Create the dropdown menu
        const dropdownMenu = document.createElement('ul');
        dropdownMenu.classList.add('dropdown-menu');

        // Check if this is a file and create View and Edit options
        if (file) {
            if (data.url && downloadEnabled()) {
                dropdownMenu.appendChild(this.actionsDropdownItem(
                    ['view-file'],
                    rowIndex,
                    '<i class="fas fa-eye" aria-hidden="true"></i> View',
                    data.url,
                ));
            }

            if (data.edit_url) {
                dropdownMenu.appendChild(this.actionsDropdownItem(
                    ['edit-file'],
                    rowIndex,
                    '<i class="fas fa-edit" aria-hidden="true"></i> Edit',
                    data.edit_url,
                ));
            }
        }

        // Only the link itself can be copied. Keep target actions disabled.
        if (data.dangling_symlink) {
            dropdownMenu.appendChild(this.actionsDropdownItem(
                ['copy-symlink'],
                rowIndex,
                '<i class="fas fa-copy" aria-hidden="true"></i> Copy symbolic link',
            ));
        } else {
            dropdownMenu.appendChild(this.actionsDropdownItem(
                ['rename-file'],
                rowIndex,
                '<i class="fas fa-font" aria-hidden="true"></i> Rename',
            ));
        }

        // Create Download option if it's enabled and the URL exists
        if (downloadEnabled() && data.download_url) {
            dropdownMenu.appendChild(this.actionsDropdownItem(
                ['download-file'],
                rowIndex,
                '<i class="fas fa-download" aria-hidden="true"></i> Download',
                data.download_url,
            ));
        }

        // Add favorite shortcut to directories
        if (!file) {
            dropdownMenu.appendChild(this.actionsDropdownItem(
                ['add-favorite'],
                rowIndex,
                '<i class="fas fa-heart" aria-hidden="true"></i> Favorite'
            ));
        }
 
        // Add a divider between options
        if (dropdownMenu.children.length > 0) {
            dropdownMenu.appendChild(this.actionsDropdownDivider());
        }

        // Create the Delete option
        dropdownMenu.appendChild(this.actionsDropdownItem(
            ['delete-file', 'text-danger'],
            rowIndex,
            '<i class="fas fa-trash" aria-hidden="true"></i> Delete',
        ));

        // Append the dropdown menu to the button group
        btnGroup.appendChild(dropdownMenu);

        // Return the button group element html as a string
        return btnGroup.outerHTML;
    }

    updateDatatablesStatus() {
        // from "function info ( api )" of https://cdn.datatables.net/select/1.3.1/js/dataTables.select.js
        let api = this._table;
        let rows = api.rows({ selected: true }).flatten().length,
            page_info = api.page.info(),
            msg = page_info.recordsTotal == page_info.recordsDisplay ? `Showing ${page_info.recordsDisplay} rows` : `Showing ${page_info.recordsDisplay} of ${page_info.recordsTotal} rows`;

        $('#directory-contents_info').html(`${msg} - ${rows} rows selected`);
    }

    restoreHistoryEntry() {
        // Back/Forward already changed history.state. File actions resolve names
        // against it, so discard the previous rows even if the new fetch fails.
        this._table.rows().deselect();
        this._table.clear().draw();
        $('#select_all').prop('checked', false);
        $('#path-breadcrumbs, #shell-wrapper').empty();
        this.updateGlobus();
        $(CONTENTID + '_caption').text('');
        return this.goto(location.href, false);
    }

    goto(url, pushState = true) {
        this._navigation = { url, pushState };
        return this.reloadTable();
    }

    finishNavigation({ url, pushState }, data) {
        $('#path-breadcrumbs').html(this.cleanHtml(data.breadcrumbs_html));
        if (pushState && url !== history.state.currentDirectoryUrl && location.href !== url) {
            // Clear search query when moving to another directory.
            this._table.search('').draw();

            history.pushState({
                currentDirectory: data.path,
                currentDirectoryUrl: data.url,
                currentFilesPath: data.files_path,
                currentFavoritesPath: history.state.currentFavoritesPath,
                currentFilesUploadPath: data.files_upload_path,
                currentFilesystem: data.filesystem,
                currentFilenames: Array.from(data.files, x => x.name)
            }, data.name, data.url);
        }
        this.updateGlobus();
    }
}
