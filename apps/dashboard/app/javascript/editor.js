'use strict';

import ace from 'ace-code/esm-resolver';
import { isSafeViewingEnabled, SAFE_VIEWING_CHANGE_EVENT } from './dark_mode.js';

const KEY_PREFIX = "ood_editor_store_";
const LIGHT_THEME_KEY = 'theme';
const DARK_THEME_KEY = 'theme_dark';
const DEFAULT_LIGHT_THEME = 'ace/theme/solarized_light';
const DEFAULT_DARK_THEME = 'ace/theme/twilight';

function themePreferenceKey() {
  return isSafeViewingEnabled() ? DARK_THEME_KEY : LIGHT_THEME_KEY;
}

function resolveEditorTheme() {
  if (isSafeViewingEnabled()) {
    return getUserPreference(DARK_THEME_KEY) || DEFAULT_DARK_THEME;
  }
  return getUserPreference(LIGHT_THEME_KEY) || DEFAULT_LIGHT_THEME;
}

function normalizeKey(key) {
  return `${KEY_PREFIX}${key}`;
}

// Set localStorage. Adds a key prefix to reduce overlap likelihood.
function setLocalStorage(key, value) {
  localStorage.setItem(normalizeKey(key), value);
  return null;
}

// Get localStorage. Adds a key prefix added by setter.
function getLocalStorage(key) {
  return localStorage.getItem(normalizeKey(key));
}

// Set a user preference key to a specific value.
function setUserPreference(key, value) {
  return setLocalStorage(normalizeKey(key), value);
}

// Get the current value of the key from preferences.
function getUserPreference(key) {
  return getLocalStorage(normalizeKey(key));
}

jQuery(function () {

  $('[data-toggle="tooltip"]').tooltip();

  const editorElement = document.querySelector('#editor');
  const apiUrl = editorElement.dataset.api;
  const filePath = editorElement.dataset.path;

  // Do not load the ace editor if the element is not available
  // ex. for directory views
  if ($('#editor').length) {
    $('#error').hide();
    // Initialize the ace editor
    const editor = ace.edit("editor");
    const loading = false;

    setOptions();
    initializeEditor();
    setBeforeUnloadState();
    editor.setReadOnly(false);

    function initializeEditor() {

      // Disables/enables the save button and binds the window popup if there are changes
      editor.on("change", function () {
        // The dirtyCounter is an undocumented array in the UndoManager
        // Changing the editor only modifies the dirtyCounter after the event is over,
        // so we set it manually on change to apply the proper unload state
        // https://github.com/ajaxorg/ace/blob/4a55188fdb0eee9e2d3854f175e67408a1e47655/lib/ace/undomanager.js#L164
        editor.session.getUndoManager().dirtyCounter++;
        setBeforeUnloadState();
      });

      // Mark the editor as clean after load.
      editor.session.getUndoManager().markClean();

      // Disable the save button after the initial load
      // Modifying settings and adding data to the editor makes the UndoManager "dirty"
      // so we have to explicitly re-disable it on page ready.
      $("#save-button").prop("disabled", true);

      // Set the caret at inside the editor on load.
      editor.focus();

      // Force Unix-style newlines to fix Windows copy-paste issues.
      editor.getSession().setNewLineMode('unix'); 
    };

    function setSaveButtonState() {
      $("#save-button").prop("disabled", editor.session.getUndoManager().isClean());
    };

    function setBeforeUnloadState() {
      if (loading) {
        editor.session.getUndoManager().markClean();
      };

      setSaveButtonState();

      window.onbeforeunload = function (e) {
        if (!editor.session.getUndoManager().isClean()) {
          return 'You have unsaved changes!';
        } else {
          // return nothing
        };
      };
    };

    // Toggles a spinner in place of the save icon
    function toggleSaveSpinner() {
      $("#save-icon").toggleClass("glyphicon-save");
      $("#save-icon").toggleClass("glyphicon-refresh");
      $("#save-icon").toggleClass("glyphicon-spin");
    };

    // Toggles a checkbox in place of the save icon
    function toggleSaveConfirmed() {
      $("#save-icon").toggleClass("glyphicon-save");
      $("#save-icon").toggleClass("glyphicon-saved");
      $("#save-button").toggleClass("file-saved")
    };

    // Sets the key binding to the selected option
    function setKeyBinding() {
      var binding = $("#keybindings option:selected").val();
      if (binding == "default") {
        binding = null;
      }
      editor.setKeyboardHandler(binding);
    };

    // Change the font size
    $("#fontsize").on('change', function () {
      editor.setFontSize($("#fontsize option:selected").val());
      setUserPreference('fontsize', $("#fontsize option:selected").val());
    });

    // Change the key bindings
    $("#keybindings").on('change', function () {
      setKeyBinding();
      setUserPreference('keybindings', $("#keybindings option:selected").val());
    });

    // Change the theme
    $("#theme").on('change', function () {
      const theme = $("#theme option:selected").val();
      editor.setTheme(theme);
      setUserPreference(themePreferenceKey(), theme);
    });

    document.addEventListener(SAFE_VIEWING_CHANGE_EVENT, () => {
      const theme = resolveEditorTheme();
      $("#theme").val(theme);
      editor.setTheme(theme);
    });

    // Change the mode
    $("#mode").on('change', function () {
      editor.getSession().setMode("ace/mode/" + $("#mode option:selected").val());
      setUserPreference('mode', $("#mode option:selected").val());
    });

    // Change the word wrap setting
    $("#wordwrap").on('change', function () {
      editor.getSession().setUseWrapMode(this.checked);
      setUserPreference('wordwrap', $("#wordwrap").is(':checked'));
    });

    // Change the soft tab setting
    $("#soft_tabs").on('change', function () {
      editor.getSession().setUseSoftTabs(this.checked);
      setUserPreference('soft_tabs', this.checked);
    });

    // Save button onclick handler
    // sends the content to the cloudcmd api via PUT request
    $("#save-button").on('click', function () {
      if (apiUrl !== "") {
        $("#save-button").prop("disabled", true);
        toggleSaveSpinner();
        $.ajax({
          url: apiUrl,
          type: 'PUT',
          data: editor.getValue(),
          headers: {
            'Content-Type': 'text/plain',
            'X-CSRF-Token': $('meta[name="csrf-token"]').attr('content')
          },
          success: function (_data) {
            toggleSaveSpinner();
            toggleSaveConfirmed();
            setTimeout(function () {
              toggleSaveConfirmed();
            }, 2000);

            editor.session.getUndoManager().markClean();
            $("#save-button").prop("disabled", editor.session.getUndoManager().isClean());
            setBeforeUnloadState();
          },
          error: function (request, _status) {
            var error = request.responseJSON?.error_message;
            if (error === undefined) {
              error = '';
            }
            alert(`An error occurred attempting to save this file!\n${error}`);
            toggleSaveSpinner();
          }
        });
      } else {
        console.log("Can't save this!");
      };
    });

    // Sets the dropdown and mode from the file extension when Ace knows it.
    // Unknown extensions keep the mode from the user preference.
    // The select is updated without a change event so that preference is not overwritten.
    function setModeFromModelist() {
      ace.config.loadModule("ace/ext/modelist", function (modelist) {
        const mode = modelist.getModeForPath(filePath);
        if (mode.name === "text" && !filePath.endsWith(".txt")) return;

        $("#mode").val(mode.name);
        editor.session.setMode(mode.mode);
      });
    };


    // Restore saved editor preferences, falling back to defaults for new users.
    function setOptions() {
      $("#keybindings").val(getUserPreference('keybindings') || "default");
      setKeyBinding();
      $('#fontsize').val(getUserPreference('fontsize') || '14px');
      editor.setFontSize($("#fontsize option:selected").val());
      $("#mode").val(getUserPreference('mode') || "text");
      editor.session.setMode("ace/mode/" + $("#mode option:selected").val());
      setModeFromModelist();
      const theme = resolveEditorTheme();
      $("#theme").val(theme);
      editor.setTheme(theme);
      $("#wordwrap").prop("checked", getUserPreference('wordwrap') === "true");
      editor.getSession().setUseWrapMode($("#wordwrap").is(':checked'));

      // default to use soft tabs for backward compatibility.
      let tabs = getUserPreference('soft_tabs');
      if(tabs === null) {
        tabs = "true";
      }
      $("#soft_tabs").prop("checked", tabs === "true");
      editor.getSession().setUseSoftTabs($("#soft_tabs").is(':checked'));
    };

    initializeEditor();
  }
});
