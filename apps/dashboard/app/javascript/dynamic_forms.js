'use strict';
import { ariaNotify } from './utils'
// these are initialized in makeChangeHandlers
var idPrefix = undefined;
var shortNameRex = undefined;

// @example ['NodeType', 'Cluster']
const formTokens = [];

// simple lookup table to indicate that the change handler is setup between two
// elements. I.e., {'cluster': [ 'node_type' ] } means that changes to cluster
// trigger changes to node_type
const optionForHandlerCache = {};
const exclusiveOptionForHandlerCache = {};


// simples array of string ids for elements that have a handler
const minMaxHandlerCache = [];
const setHandlerCache = [];
// hide handler cache is a map in the form '{ from: [hideThing1, hideThing2] }'
const hideHandlerCache = {};
const labelHandlerCache = {};
const helpHandlerCache = [];
// Lookup tables for setting min & max values
// for different directives.
const minMaxLookup = {};
const setValueLookup = {};
const hideLookup = {};
const labelLookup = {};
const helpLookup = {};

// aliasLookup is a nested hash of the form
// {optionId: {value: alias}}
// Note that values can have special characters so you must access with [] operator
const aliasLookup = {};

// the value of the option that was selected when every option of a select got
// hidden, so it can be selected again once it's shown. It's a hash of the form
// {targetId: value}
const hiddenSelectedLookup = {};

// the regular expression for mountain casing
const mcRex = /[-_]([a-z])|([_-][0-9])|([\/])/g;

// whether we're still initializing or not
let initializing = true;

function idWithPrefix(name) {
  return `${idPrefix}_${name.toLowerCase()}`;
};

// here the simple name for 'batch_connect_session_context_cluster'
// is just 'cluster'.
function shortId(elementId) {
  const match = elementId.match(shortNameRex);

  if (match.length >= 1) {
    return match[1];
  } else {
    return '';
  };
};

/**
 * Mountain case the words from a string, by tokenizing on [-_].  In the
 * simplest case it just capitalizes.
 *
 * There is a special case where separators are followed numbers. In this case
 * The separator is kept as a hyphen because that's how jQuery expects it.
 *
 * @param      {string}  str     The word string to mountain case
 *
 * @example  given 'foo' this returns 'Foo'
 * @example  given 'foo-bar' this returns 'FooBar'
 * @example  given 'physics_1234' this returns 'Physics-1234'
 */
// Convert dashed to camelCase
function mountainCaseWords(str) {
  const lower = str.toLowerCase();
  const first = lower.charAt(0).toUpperCase();
  const rest = lower.slice(1).replace(mcRex, function(_all, letter, prefixedNumber, slash) {
    if(letter){
      return letter.toUpperCase();
    }else if(prefixedNumber){
      return prefixedNumber.replace('_','-');
    }else if(slash){
      return '_';
    }
  });

  return  `${first}${rest}`;
}

/**
 * Format passed string to snake_case. All characters become lowercase. Existing
 * underscores are unchanged and dashes become underscores. Underscores are added 
 * before locations where an uppercase character is followed by a lowercase character.
 *
 * @param      {string}  str     The word string to snake case
 *
 * @example  given 'MountainCase' this returns 'mountain_case'
 * @example  given 'camelCase' this returns 'camel_case'
 * @example  given 'OSC_JUPYTER' this returns 'osc_jupyter'
 */
function snakeCaseWords(str) {
  if(str === undefined) {
    return undefined;
  } else if(str === "") {
    return "";
  }

  // find all the capital case words and if none are found, we'll just basically
  // return the same string.
  const rex = /([A-Z]{1}[a-z]*[0-9]*)|([^-_]+)/g;
  const words = String(str).match(rex);

  // filter out empty matches to avoid having a _ at the end.
  return words.filter(word => word != '').map(word => word.toLowerCase()).join('_');
}

/**
 *
 * @param {Array} elements
 */
function memorizeElements(elements) {
  elements.each((_i, ele) => {
    formTokens.push(mountainCaseWords(shortId(ele['id'])));
  });
};

function makeChangeHandlers(prefix){

  // initialize some global variables.
  idPrefix = prefix;
  shortNameRex = new RegExp(`${idPrefix}_([\\w\\-]+)`);

  const allElements = $(`[id^=${idPrefix}]`);
  memorizeElements(allElements);

  // Disable already-hidden disable_when_hidden fields before handlers
  // run so their data-set / min-max bindings do not apply while hidden.
  $('[data-disable-when-hidden="true"].d-none').each((_i, wrapper) => {
    $(wrapper).find('input, select, textarea, button').prop('disabled', true);
  });

  allElements.each((_i, element) => {
    if (element['type'] == "select-one"){
      let optionSearch = `#${element['id']} option`;
      let options = $(optionSearch);
      options.each((_i, opt) => {
          // the variable 'opt' is just a data structure, not a jQuery result. 
          // it has no attr, data, show or hide methods so we have to query
          // for it again
          let data = $(`${optionSearch}`).filter(function() {
            return (this.index === opt.index);
          }).data();
          let keys = Object.keys(data).sort();
          if(keys.length !== 0) {
            keys.forEach((key) => {
              if(key.startsWith('optionFor')) {
                let token = key.replace(/^optionFor/,'');
                addOptionForHandler(idFromToken(token), element['id']);
              } else if (key.startsWith('exclusiveOptionFor')) {
                let token = key.replace(/^exclusiveOptionFor/, '');
                addExclusiveOptionForHandler(idFromToken(token), element['id']);
              } else if(key.startsWith('max') || key.startsWith('min')) {
                addMinMaxForHandler(element['id'], opt.index, key, data[key]);
              } else if(key.startsWith('set')) {
                addSetHandler(element['id'], opt.value, key, data[key]);
              } else if(key.startsWith('hide')) {
                addHideHandler(element['id'], opt.value, key, data[key]);
              } else if(key.startsWith('label')) {
                addLabelHandler(element['id'], opt.value, key, data[key]);
              } else if(key.startsWith('alias')) {
                cacheAliases(element['id']);
              } else if(key.startsWith('help')) {
                addHelpHandler(element['id'], opt.index, key, data[key]);
              }
            });
          }
      });
    } else if(element['type'] == "checkbox") {
      let data = $(element).data();
      let keys = Object.keys(data);
      if(keys.length !== 0) {
        keys.forEach((key) => {
          if(key.startsWith('hide')) {
            let tokens = parseCheckedWhen(key);
            if(tokens !== undefined){
              addHideHandler(element['id'], tokens['value'], tokens['key'], data[key]);
            }
          }
        });
      }
    }
  });
  initializing = false;
};

function addHideHandler(optionId, option, key, configValue) {
  const changeId = idFromToken(key.replace(/^hide/,''));

  if(hideLookup[optionId] === undefined) hideLookup[optionId] = new Table(changeId, undefined);
  const table = hideLookup[optionId];
  table.put(changeId, option, configValue);

  if(hideHandlerCache[optionId] === undefined) hideHandlerCache[optionId] = [];

  if(!hideHandlerCache[optionId].includes(changeId)) {
    const changeElement = $(`#${optionId}`);

    changeElement.on('change', (event) => {
      updateVisibility(event, changeId);
    });

    hideHandlerCache[optionId].push(changeId);
  }

  updateVisibility({ target: document.querySelector(`#${optionId}`) }, changeId);
};

function newLabel(changeElement, key) {
  const selectedOptionLabelIndex = changeElement[0].selectedIndex;
  const selectedOptionLabel = changeElement[0].options[selectedOptionLabelIndex];
  return selectedOptionLabel.dataset[key];
};

function captureDefaultLabel(changeId) {
  const wrapper = $(`#${changeId}_wrapper`);
  if (wrapper.data('defaultLabel') !== undefined) return;

  const label = $(`label[for="${changeId}"]`);
  wrapper.data('defaultLabel', label.length ? label[0].innerHTML : '');
}

function updateLabel(changeId, changeElement, key) {
  if (changeId === undefined) return;

  captureDefaultLabel(changeId);
  const labelContent = newLabel(changeElement, key);
  const defaultLabel = $(`#${changeId}_wrapper`).data('defaultLabel');
  const contentToSet = labelContent === undefined ? defaultLabel : labelContent;
  const originalInfo = getWidgetInfo(changeId);
  $(`label[for="${changeId}"]`)[0].innerHTML = contentToSet;
  ariaStream(`Changed label on ${originalInfo} to new label ${contentToSet}`);
}

function addLabelHandler(optionId, option, key, configValue) {
  const changeId = idFromToken(key.replace(/^label/, ''));
  const changeElement = $(`#${optionId}`);

  if(labelLookup[optionId] === undefined) labelLookup[optionId] = new Table(changeId, undefined);
  const table = labelLookup[optionId];
  table.put(changeId, option, configValue);

  if(labelHandlerCache[optionId] === undefined) labelHandlerCache[optionId] = [];

  if(!labelHandlerCache[optionId].includes(changeId)) {
    changeElement.on('change', (event) => {
      updateLabel(changeId, changeElement, key);
    });
  };

  updateLabel(changeId, changeElement, key);
};

/**
 *
 * @param {*} subjectId batch_connect_session_context_node_type
 * @param {*} option gpu
 * @param {*} key helpNodeTypeForClusterAscend
 * @param {*} configValue 'GPU nodes on Ascend ...'
 *
 * node_type:
 *   widget: select
 *   options:
 *    - [
 *        'gpu',
 *        data-help-node-type-for-cluster-ascend: 'GPU nodes on Ascend ...'
 *      ]
 */
function addHelpHandler(subjectId, option, key, configValue) {
  subjectId = String(subjectId || '');

  const configObj = parseHelpFor(key);
  const objectId = configObj['subjectId'];
  // this is the id of the target object we're setting the help for.
  // if it's undefined - there's nothing to do, it was likely configured wrong.
  if(objectId === undefined) return;

  const secondDimId = configObj['predicateId'];
  const secondDimValue = configObj['predicateValue'];

  // several subjects can try to change the object, so the table lookup key has to have both
  const lookupKey = `${subjectId}_${objectId}`;
  if(helpLookup[lookupKey] === undefined) helpLookup[lookupKey] = new Table(subjectId, secondDimId);
  const table = helpLookup[lookupKey];
  table.put(String(option), secondDimValue, configValue);

  let cacheKey = `${objectId}_${subjectId}_${secondDimId}`;
  if(!helpHandlerCache.includes(cacheKey)) {
    const changeElement = $(`#${subjectId}`);

    changeElement.on('change', (event) => {
      toggleHelp(event, objectId, secondDimId);
    });

    helpHandlerCache.push(cacheKey);
  }

  cacheKey = `${objectId}_${secondDimId}_${subjectId}`;
  if(secondDimId !== undefined && !helpHandlerCache.includes(cacheKey)){
    const secondEle = $(`#${secondDimId}`);

    secondEle.on('change', (event) => {
      toggleHelp(event, objectId, subjectId);
    });

    helpHandlerCache.push(cacheKey);
  }

  toggleHelp({ target: document.querySelector(`#${subjectId}`) }, objectId, secondDimId);
};

function captureDefaultHelp(changeId) {
  const wrapper = $(`#${changeId}_wrapper`);
  if (wrapper.data('defaultHelp') !== undefined) return;

  const helpSmall = wrapper.find('small').first();
  wrapper.data('defaultHelp', helpSmall.length > 0 ? helpSmall.text() : '');
}

/**
 * Resolve a value from a two-dimensional lookup table given a change event.
 * Either dimension can fire the event; this finds the correct table and axes.
 */
 function valueFromLookupTable(event, changeId, otherId, lookup) {
  // many subjects can change the object, so we have to find the correct table
  // in the form <subject>_<object>
  let lookupKey = `${event.target['id']}_${changeId}`;
  if(lookup[lookupKey] === undefined) {
    lookupKey = `${otherId}_${changeId}`;
  }

  const table = lookup[lookupKey];
  let x = undefined, y = undefined;

  // in the example of cluster & node_type, either element can trigger a change
  // so let's figure out the axis' based on the change element's id.
  if(event.target['id'] == table.x) {
    x = String(event.target.selectedIndex);
    y = snakeCaseWords($(`#${otherId}`).val());
  } else {
    y = snakeCaseWords(event.target.value);
    x = String($(`#${otherId} option:selected`).index());
  }

  return table.get(x, y);
}

/**
 * Update the help text of `changeId` based on the
 * event, the `otherId` and the settings in helpLookup table.
 */
 function toggleHelp(event, changeId, otherId) {
  if (changeId === undefined) return;

  captureDefaultHelp(changeId);

  const helpContent = valueFromLookupTable(event, changeId, otherId, helpLookup);
  const wrapper_id = `#${changeId}_wrapper`;
  const defaultHelp = $(wrapper_id).data('defaultHelp');
  const contentToSet = helpContent === undefined ? defaultHelp : helpContent;
  var helpElement = $(`${wrapper_id} small p`);

  if (contentToSet === '' && helpElement.length === 0) return;

  if (helpElement.length == 0) {
    const small = document.createElement('small');
    small.classList.add('form-text', 'text-muted');
    helpElement = document.createElement('p');
    $(helpElement).appendTo($(small).appendTo($(wrapper_id).children()[0]));
  }
  $(helpElement).text(contentToSet);
  ariaStream(`Changed help text on ${getWidgetInfo(changeId)} to ${contentToSet}`);
}

/**
 *
 * @param {*} subjectId batch_connect_session_context_node_type
 * @param {*} option gpu
 * @param {*} key maxNumCoresForClusterAnnieOakley
 * @param {*} configValue 42
 *
 * node_type:
 *   widget: select
 *   options:
 *    - [
 *        'gpu',
 *        data-max-num-cores-for-cluster-annie-oakley: 42
 *      ]
 */
function addMinMaxForHandler(subjectId, option, key,  configValue) {
  subjectId = String(subjectId || '');
  configValue = parseInt(configValue);

  const configObj = parseMinMaxFor(key);
  const objectId = configObj['subjectId'];
  // this is the id of the target object we're setting the min/max for.
  // if it's undefined - there's nothing to do, it was likely configured wrong.
  if(objectId === undefined) return;

  const secondDimId = configObj['predicateId'];
  const secondDimValue = configObj['predicateValue'];

  // several subjects can try to change the object, so the table lookup key has to have both
  const lookupKey = `${subjectId}_${objectId}`;
  if(minMaxLookup[lookupKey] === undefined) minMaxLookup[lookupKey] = new Table(subjectId, secondDimId);
  const table = minMaxLookup[lookupKey];
  table.put(String(option), secondDimValue, {[minOrMax(key)] : configValue });

  let cacheKey = `${objectId}_${subjectId}_${secondDimId}`;
  if(!minMaxHandlerCache.includes(cacheKey)) {
    const changeElement = $(`#${subjectId}`);

    changeElement.on('change', (event) => {
      toggleMinMax(event, objectId, secondDimId);
    });

    minMaxHandlerCache.push(cacheKey);
  }

  cacheKey = `${objectId}_${secondDimId}_${subjectId}`;
  if(secondDimId !== undefined && !minMaxHandlerCache.includes(cacheKey)){
    const secondEle = $(`#${secondDimId}`);

    secondEle.on('change', (event) => {
      toggleMinMax(event, objectId, subjectId);
    });

    minMaxHandlerCache.push(cacheKey);
  }

  toggleMinMax({ target: document.querySelector(`#${subjectId}`) }, objectId, secondDimId);
}

/**
 *
 * @param {*} optionId batch_connect_session_context_classroom
 * @param {*} option 'PHY_9000'
 * @param {*} key setAccount
 * @param {*} configValue 'phy3005'
 *
 * classroom:
 *   widget: select
 *   options:
 *    - [
 *        'Physics Maximum', 'PHY_9000',
 *        data-set-account: 'phy3005'
 *      ]
 */
function addSetHandler(optionId, option, key, configValue) {
  const k = key.replace(/^set/,'');
  const id = String(idFromToken(k));
  if(id === 'undefined') return;

  // id is account. optionId is classroom
  let cacheKey = `${id}_${optionId}`
  if(setValueLookup[cacheKey] === undefined) setValueLookup[cacheKey] = new Table(optionId, undefined);
  const table = setValueLookup[cacheKey];
  table.put(option, undefined, configValue);

  if(!setHandlerCache.includes(cacheKey)) {
    const changeElement = $(`#${optionId}`);

    changeElement.on('change', (event) => {
      setValue(event, id);
    });

    setHandlerCache.push(cacheKey);
  }

  setValue({ target: document.querySelector(`#${optionId}`) }, id);
}

function setValue(event, changeId) {
  if (event.target.disabled) return;

  const chosenVal = event.target.value;
  const cacheKey = `${changeId}_${event.target['id']}`
  const table = setValueLookup[cacheKey];
  if (table === undefined) return;

  var changeVal = table.get(chosenVal, undefined);
  if (changeVal === undefined) return;

  const element = document.getElementById(changeId);
  const isCheckbox = element.type === "checkbox";

  // checkboxes needs to cast number values from the table
  // to strings because element.value will be a string type.
  if(isCheckbox) {
    changeVal = String(changeVal);
  }

  const matches = element.value === changeVal;
  const needUpdate = isCheckbox ? element.checked !== matches : !matches;

  if (needUpdate) {
    if (isCheckbox) {
      element.checked = matches;
    } else {
      element.value = changeVal;
    }

    const elementInfo = getWidgetInfo(changeId);
    ariaStream(`Set ${elementInfo} to value ${changeVal}`);
    element.dispatchEvent(new Event('change', { bubbles: true }));
  }
}

/**
 *
 *  This is a simple table class to describe the relationship between
 *  two different element types as a table with named columns.
 *
 *  table.get('gpu','owens') would return the value shown.
 *
 *      'oakley'   |                    |                |
 *      'owens'    | { min: 3, max: 42} |                |
 *                 |  'gpu'             |   'hugemem'    |
 *
 * In the simple case, it's a 1d vector instead of a 2d matrix. This
 * allows for, say, gpu to have the same min & max across clusters.
 */
class Table {
  constructor(x, y) {
    // FIXME: probably need to make Vector class? Wouldn't want to add a flag to the constructor.
    // we don't use x or y internally, though x is used externally.
    this.x = x;
    this.xIdxLookup = {};

    this.y = y;
    this.yIdxLookup = {};
    this.table = y === undefined ? [] : [[]];
  }

  put(x, y, value) {
    if(!x) return;
    x = snakeCaseWords(x);
    y = snakeCaseWords(y);

    if(this.xIdxLookup[x] === undefined) this.xIdxLookup[x] = Object.keys(this.xIdxLookup).length;
    if((y || y === "") && this.yIdxLookup[y] === undefined) this.yIdxLookup[y] = Object.keys(this.yIdxLookup).length;

    const xIdx = this.xIdxLookup[x];
    const yIdx = this.yIdxLookup[y];

    if(this.table[xIdx] === undefined ){
      this.table[xIdx] = y === undefined ? undefined : [];
    }

    // if y's index is defined, then it's a 2d matrix. Otherwise a 1d vector.
    if(yIdx === undefined) {
      if(this.table[xIdx] === undefined){
        this.table[xIdx] = value;
      } else {
        const prev = this.table[xIdx];
        const newer = value;
        if(typeof newer == 'string' && typeof prev == 'string'){
          this.table[xIdx] = newer;
        } else {
          this.table[xIdx] = Object.assign(prev, newer);
        }
      }
    } else {
      if(this.table[xIdx][yIdx] === undefined){
        this.table[xIdx][yIdx] = value;
      } else {
        const prev = this.table[xIdx][yIdx];
        const newer = value;
        if(typeof newer == 'string' && typeof prev == 'string'){
          this.table[xIdx][yIdx] = newer;
        } else {
          this.table[xIdx][yIdx] = Object.assign(prev, newer);
        }
      }
    }
  }

  get(x, y) {
    const xIdx = this.xIdxLookup[snakeCaseWords(x)];
    const yIdx = this.yIdxLookup[snakeCaseWords(y)];

    if(this.table[xIdx] === undefined){
      return undefined;
    }else if(y === undefined){
      return this.table[xIdx];
    }else {
      return this.table[xIdx][yIdx];
    }
  }
}

/**
 * Update the visibility of `changeId` based on the
 * event and what's in the hideLookup table.
 */
function updateVisibility(event, changeId) {
  const val = valueFromEvent(event);
  const id = event.target['id'];
  const elementInfo = getWidgetInfo(changeId);
  const defaultHidden = $(`#${changeId}_wrapper`).data('hideByDefault')
  const hide = hideLookup[id].get(changeId, val);
  
  if((hide === false) || (hide === undefined && !initializing && !defaultHidden)) {
    toggleItemVisible(changeId, true);
    ariaStream(`Revealed form item ${elementInfo}`);
  } else if ((hide === true) || (hide === undefined && !initializing && defaultHidden)) {
    toggleItemVisible(changeId, false);
    ariaStream(`Hid form item ${elementInfo}`);
  }
}

function toggleItemVisible(id, makeVisible) {
  const wrapper = $(`#${id}_wrapper`);
  if (makeVisible) {
    wrapper.removeClass('d-none');
  } else {
    wrapper.addClass('d-none');
  }

  if (wrapper.is('[data-disable-when-hidden="true"]')) {
    wrapper.find('input, select, textarea, button').prop('disabled', !makeVisible);
  }
}

// extract the value from the event. With checkbox being
// handleded specially.
function valueFromEvent(event) {
  if(event.target['type'] == 'checkbox') {
    return event.target.checked ? 'checked' : 'unchecked';
  } else {
    return event.target.value;
  }
}
/**
 * Update the min & max values of `changeId` based on the
 * event, the `otherId` and the settings in minMaxLookup table.
 */
 function toggleMinMax(event, changeId, otherId) {
  if (event.target.disabled) return;

  const changeElement = $(`#${changeId}`);
  const mm = valueFromLookupTable(event, changeId, otherId, minMaxLookup);
  const prev = {
    min: parseInt(changeElement.attr('min')),
    max: parseInt(changeElement.attr('max')),
  };

  var ariaMsg = 'Set ';
  var ariaMsgLength = ariaMsg.length;
  [ 'max', 'min' ].forEach((dim) => {
    if(mm && mm[dim] !== undefined) {
      changeElement.attr(dim, mm[dim]);
      if (ariaMsg.length > ariaMsgLength){
        ariaMsg += ' and ';
      }
      ariaMsg += `${dim}imum limit to ${mm[dim]}`;
    }
  });

  const val = clamp(parseInt(changeElement.val()), prev, mm)
  if (val !== undefined) {
    changeElement.attr('value', val);
    changeElement.val(val);
    ariaMsg += ` and set current value to ${val}`;
  }

  if (ariaMsg.length > ariaMsgLength){
    ariaMsg += ` for ${getWidgetInfo(changeId)}`;
    ariaStream(ariaMsg);
  }
}

function clamp(currentValue, previous, next) {
  if(next === undefined){
    return undefined;

  // you've set the boundary, so when you go to the next value - keep it at the next's boundary
  } else if(currentValue === previous['min']) {
    return next['min'];
  } else if(currentValue === previous['max']) {
    return next['max'];

  // otherwise you could be up or down shifting to fit within the next's boundaries
  } else if(currentValue <= next['min']) {
    return next['min'];
  } else if(currentValue >= next['max']) {
    return next['max'];
  } else {
    return undefined;
  }
}

function sharedOptionForHandler(causeId, targetId, optionForType) {
  const changeId = String(causeId || '');
  let handlerCache = null;

  if (optionForType == 'optionFor') {
    if (optionForHandlerCache[causeId] == undefined) optionForHandlerCache[causeId] = [];
    handlerCache = optionForHandlerCache;
  } else if (optionForType == 'exclusiveOptionFor') {
    if (exclusiveOptionForHandlerCache[causeId] == undefined) exclusiveOptionForHandlerCache[causeId] = [];
    handlerCache = exclusiveOptionForHandlerCache;
  }
  
  if(changeId.length == 0 || handlerCache[causeId].includes(targetId)) {
    // nothing to do. invalid causeId or we already have a handler between the 2
    return;
  }

  let causeElement = $(`#${causeId}`);

  if(targetId && causeElement) {
    // cache the fact that there's a new handler here
    handlerCache[causeId].push(targetId);

    causeElement.on('change', (event) => {
      if (optionForType == 'exclusiveOptionFor') {
        toggleExclusiveOptionsFor(event, targetId);
      } else if (optionForType == 'optionFor') {
        toggleOptionsFor(event, targetId);
      }
    });

    // fake an event to initialize
    if (optionForType == 'exclusiveOptionFor') {
      toggleExclusiveOptionsFor({ target: document.querySelector(`#${causeId}`) }, targetId);
    } else if (optionForType == 'optionFor') {
      toggleOptionsFor({ target: document.querySelector(`#${causeId}`) }, targetId);
    }
  }
}

function addOptionForHandler(causeId, targetId) {
  sharedOptionForHandler(causeId, targetId, 'optionFor');
};

function addExclusiveOptionForHandler(causeId, targetId) {
  sharedOptionForHandler(causeId, targetId, 'exclusiveOptionFor');
};

function parseCheckedWhen(key) {
  const tokens = key.match(/^hide(\w+)When(\w+)$/);

  if(tokens !== undefined && tokens.length && tokens.length == 3) {
    return {
      'key': tokens[1],
      'value': tokens[2].toLowerCase() == 'checked' ? 'checked' : 'unchecked'
    };
  } else {
    return undefined;
  }
}

/**
 *
 * @param {*} key minNumCoresForClusterAnnieOakley
 * @returns
 *
 *  {
 *    'subjectId': 'batch_connect_session_context_num_cores',
 *    'predicateId': 'batch_connect_session_context_cluster',
 *    'predicateValue': 'annie_oakley'
 *  }
 */
function parseMinMaxFor(key) {
  let k = undefined;
  let predicateId = undefined;
  let predicateValue = undefined;
  let subjectId = undefined;

  if(key.startsWith('min')) {
    k = key.replace(/^min/,'');
  } else if(key.startsWith('max')) {
    k = key.replace(/^max/, '')
  }

  //trying to parse maxNumCoresForClusterOwens
  const tokens = k.match(/^(\w+)For(\w+)$/);

  if(tokens == null) {
    // the key is likely just maxNumCores with no For clause
    subjectId = idFromToken(k);

  } else if(tokens.length == 3) {
    const subject = tokens[1];
    const predicateFull = tokens[2];
    subjectId = idFromToken(subject);

    const predicateTokens = predicateFull.split(/(?=[A-Z])/);
    if(predicateTokens && predicateTokens.length >= 2) {

      // if there are only 2 tokens then it's like 'ClusterOwens' which is easy
      if(predicateTokens.length == 2) {
        predicateId = idFromToken(predicateTokens[0]);
        predicateValue = predicateTokens[1];

      // else it's like NodeTypeFooBar, so it's a little more difficult
      } else {
        let tokenString = '';
        let done = false;
        predicateTokens.forEach((pt, idx) => {
          if(done) { return; }

          tokenString = `${tokenString}${pt}`
          let tokenId = idFromToken(tokenString);
          if(tokenId !== undefined) {
            done = true;
            predicateId = tokenId;
            predicateValue = predicateTokens.slice(idx+1).join('');
          }
        })
      }
    }
  }

  return {
    'subjectId': subjectId,
    'predicateId': predicateId,
    'predicateValue': snakeCaseWords(predicateValue),
  }
}

/**
 *
 * @param {*} key helpNodeTypeForClusterAscend
 * @returns
 *
 *  {
 *    'subjectId': 'batch_connect_session_context_node_type',
 *    'predicateId': 'batch_connect_session_context_cluster',
 *    'predicateValue': 'ascend'
 *  }
 */
 function parseHelpFor(key) {
  // reuse the same For-clause parser as min/max
  return parseMinMaxFor(key.replace(/^help/, 'min'));
}

function minOrMax(key) {
  if(key.startsWith('min')){
    return 'min';
  } else if(key.startsWith('max')){
    return 'max';
  } else {
    return null;
  }
}

/**
 * Turn a MountainCase token into a form element id.
 * If the input MountainCase string *starts with* one of our memorized form tokens,
 * this will return the form element ID for that token.
 *
 * @example
 *  NodeType -> batch_connect_session_context_node_type
 *  NodeTypewriter -> batch_connect_session_context_node_typewriter
 *  NodeTypeForClusterFooBar -> batch_connect_session_context_node_type
 *
 * @param {*} str
 * @returns
 */
function idFromToken(str) {
  elements = formTokens.map((token) => {
    let match = str.match(`^${token}{1}`);

    if (match && match.length >= 1) {
      let ele = snakeCaseWords(match[0]);
      return idWithPrefix(ele);
    }
  }).filter((id) => {
    return id !== undefined;
  });

  if(elements.length == 0) {
    return undefined;
  }else if(elements.length == 1) {
    return elements[0];

  // you matched multiple things. For example you're searching for
  // ClusterFilesystem and matched against both 'Cluster' and 'ClusterFilesystem'.
  // The correrct element id ends with cluster_filesystem.
  } else if(elements.length > 1) {
    const snake_case_str = snakeCaseWords(str);
    return elements.filter((element) => {
      return element.endsWith(snake_case_str);
    })[0];
  }
}

function cacheAliases(elementId) {
  // This should only run once on each select with an alias defined
  if (aliasLookup[elementId] === undefined) {
    aliasLookup[elementId] = {};
    const options = [...document.querySelectorAll(`#${elementId} option`)];
    options.forEach(option => {
      const data = option.dataset;
      Object.keys(data).forEach(key => {
        if (key.startsWith('alias')){
          const alias = key.replace(/^alias/, '');
          const value = data[key];
          aliasLookup[elementId][value] = alias;
        }
      })
    })
  }
}

/**
 * Extract the option for out of an option for directive.
 *
 * @example
 *  optionForClusterOakley -> Cluster
 *  exclusiveOptionForClusterOakley -> Cluster
 *
 * @param {*} str
 * @returns - the option for string
 */
function sharedOptionForFromToken(str, optionForType) {  
  return formTokens.map((token) => {
    let match = str.match(`^${optionForType}${token}`);

    if (match && match.length >= 1) {
      return token;
    }
  }).filter((id) => {
    return id !== undefined;
  })[0];
}

function sharedToggleOptionsFor(_event, targetId, optionForType) {
  const target = document.getElementById(targetId);
  // a single select has nothing selected when all of its options were hidden
  // before, so it needs an option chosen too once some are visible again.
  // This is checked before showing any options, because Chrome selects the
  // first enabled option by itself when an option is enabled again.
  const noneSelected = !target.multiple && target.selectedIndex === -1;
  const options = [...document.querySelectorAll(`#${targetId} option`)];
  let hideSelectedValue = undefined;
  let hideSelectedLabel = undefined;

  options.forEach(option => {
    let hide = false;

    // even though an event occurred - an option may be hidden based on the value of
    // something else entirely. We're going to hide this option if _any_ of the
    // option-for- directives apply.
    for (let key of Object.keys(option.dataset)) {
      let optionFor = '';

      optionFor = sharedOptionForFromToken(key, optionForType);
      let optionForId = idFromToken(key.replace(new RegExp(`^${optionForType}`),''));

      // it's some other directive type, so just keep going and/or not real
      if(!key.startsWith(optionForType) || optionForId === undefined) {
        continue;
      }
      const value = document.getElementById(optionForId).value;
      let optionForValue = mountainCaseWords(value);

      let optionForAlias = '';
      if ((targetId in aliasLookup) && (value in aliasLookup[targetId])) {
        optionForAlias = aliasLookup[targetId][value];
      }
      // handle special case where the very first token here is a number.
      // browsers expect a prefix of hyphens as if it's the next token.
      if (optionForValue.match(/^\d/)) {
        optionForValue = `-${optionForValue}`;
      }
      if (optionForType == 'optionFor') {
        let key = `optionFor${optionFor}${optionForValue}`;
        if (!(key in option.dataset)) {
          key = `optionFor${optionFor}${optionForAlias}`;
        }
        hide = option.dataset[key] === 'false';
      } else if (optionForType == 'exclusiveOptionFor') {
        let key = `exclusiveOptionFor${optionFor}${optionForValue}`;
        if (!(key in option.dataset)){
          key = `exclusiveOptionFor${optionFor}${optionForAlias}`;
        }
        hide = !(option.dataset[key] === 'true');
      }
      if (hide) {
        break;
      }
    };

    const targetInfo = getWidgetInfo(targetId);
    if(hide) {
      if(option.selected) {
        option.selected = false;
        hideSelectedValue = option.value;
        hideSelectedLabel = option.textContent;
      }
      var prefix = option.selected ? 'Selected' : '';
      ariaStream(`${prefix} option ${option.value} disabled for ${targetInfo}`);
      option.style.display = 'none';
      option.disabled = true;
    } else {
      ariaStream(`Option ${option.value} enabled for ${targetInfo}`);
      option.style.display = '';
      option.disabled = false;
    }
  });

  // now that we've hidden/shown everything, let's choose what should now
  // be the current selected value.
  // if you've hidden what _was_ selected or nothing is selected.
  if(hideSelectedValue !== undefined || noneSelected) {
    let others = [];
    let newSelectedOption = undefined;

    if(hideSelectedValue !== undefined) {
      others = [...document.querySelectorAll(`#${targetId} option[value='${CSS.escape(hideSelectedValue)}']`)];
    }

    // You have hidden what _was_ selected, so try to find a duplicate option that is visible
    if(others.length > 1) {
      others.forEach(ele => {
        if(ele.style.display === '') {
          newSelectedOption = ele;
          return;
        }
      });
    }

    // no duplicates by value are visible, so try one with the same label
    if (newSelectedOption === undefined && hideSelectedLabel !== undefined) {
      newSelectedOption = options.find(ele => ele.style.display === '' && ele.textContent === hideSelectedLabel);
    }

    // nothing is selected because every option was hidden, so select the option
    // that was selected then if it's visible again
    if (newSelectedOption === undefined && noneSelected && targetId in hiddenSelectedLookup) {
      newSelectedOption = options.find(ele => ele.style.display === '' && ele.value === hiddenSelectedLookup[targetId]);
    }

    // no duplicates are visible, so just pick the first visible option
    if (newSelectedOption === undefined) {
      others = document.querySelectorAll(`#${targetId} option`);
      others.forEach(ele => {
        if(newSelectedOption === undefined && ele.style.display === '') {
          newSelectedOption = ele;
        }
      });
    }

    if (newSelectedOption !== undefined) {
      newSelectedOption.selected = true;
    } else if (hideSelectedValue !== undefined) {
      // nothing visible can replace what was selected, so remember it for
      // when options are shown again and clear the selection. Otherwise the
      // browser keeps the hidden option selected, because it selects the first
      // enabled option when one is deselected, and this one wasn't disabled yet.
      hiddenSelectedLookup[targetId] = hideSelectedValue;
      target.selectedIndex = -1;
    }
    
    // now that we're done, propagate this change to data-set or data-hide handlers.
    // nothing changed if nothing was selected before or after, and firing anyway
    // could loop forever between selects that hide each other's options.
    if(hideSelectedValue !== undefined || newSelectedOption !== undefined) {
      target.dispatchEvent((new Event('change', { bubbles: true })));
    }
  }

  // a visible option is selected, so there's nothing left to restore
  const selectedOption = target.options[target.selectedIndex];
  if (selectedOption !== undefined && !selectedOption.disabled) {
    delete hiddenSelectedLookup[targetId];
  }
}

// get attributes based on widget id
function getWidgetInfo(id){
  const type = getWidgetType(id);
  const label = $(`label[for="${id}"]`);
  const labelText = label.length ? label.text().trim() : null;

  return `${type} with ${labelText ? ` label ${labelText}` : 'no label'}`;
}

function getWidgetType(id){
  return $(`#${id}_wrapper`).data('widgetType')
}

// sends a message that is immediately read by screenreaders
function ariaStream(message) {
  initializing ? null : ariaNotify(`${message}.`, false);
}

function toggleOptionsFor(_event, elementId) {
  sharedToggleOptionsFor(_event, elementId, 'optionFor');
}

function toggleExclusiveOptionsFor(_event, elementId) {
  sharedToggleOptionsFor(_event, elementId, 'exclusiveOptionFor');
};

export {
  makeChangeHandlers
}
