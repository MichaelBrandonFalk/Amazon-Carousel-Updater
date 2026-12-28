'use strict';
const $ = id => document.getElementById(id);
let current, pending = false, editedPositions = null;
function render(state) {
  document.title = `Amazon Carousel Updater V${state.version}`;
  current = state; $('version').textContent = `V${state.version} - Pure Flix / Amazon Slate`;
  $('remember').checked = state.rememberSignIn;
  $('filename').textContent = state.workbookName || 'No workbook selected';
  const sheetNames = state.sheets.map(s => s.name);
  if (JSON.stringify(Array.from($('sheet').options, o => o.text)) !== JSON.stringify(sheetNames)) {
    $('sheet').replaceChildren(...sheetNames.map((name, index) => new Option(name, String(index))));
  }
  $('sheet').value = String(state.selected);
  $('sheet').disabled = state.busy || !state.sheets.length || pending;
  const sheet = state.sheets[state.selected];
  const scope = state.scope || { mode: 'all', positions: '', name: '' };
  $('scope-mode').value = scope.mode; $('scope-positions').value = editedPositions ?? scope.positions;
  const names = sheet?.rails.map(r => r.name) || [];
  if (JSON.stringify(Array.from($('scope-carousel').options, o => o.value)) !== JSON.stringify(names)) $('scope-carousel').replaceChildren(...names.map(name => new Option(name, name)));
  if (scope.name && names.includes(scope.name)) $('scope-carousel').value = scope.name;
  $('scope-positions').hidden = scope.mode !== 'positions'; $('scope-carousel').hidden = scope.mode !== 'one';
  $('move-selected-label').hidden = scope.mode === 'all'; $('move-selected').checked = state.moveSelected;
  const full = document.querySelector('input[name="mode"]:checked').value === 'full';
  $('move-selected').disabled = state.busy || pending || !full;
  $('scope-hint').textContent = scope.mode === 'all' ? 'Content saves apply immediately. Publish Order applies the final storefront order.' : (!full ? 'Only selected carousels move; unselected titles are untouched.' : (state.moveSelected ? 'Selected contents update; Schedule uses Column A positions.' : 'Only selected titles change. Current storefront order is kept.'));
  $('rails').replaceChildren(...(sheet?.rails || []).map(rail => {
    const row = document.createElement('tr'); row.title = rail.titles.join('\n');
    for (const [index, text] of [rail.position, rail.name, state.statuses[rail.name] || (rail.dynamic ? 'Dynamic' : `${rail.titles.length} titles`)].entries()) {
      const cell = document.createElement('td'); cell.textContent = text;
      if (index === 2) cell.dataset.status = text;
      row.append(cell);
    }
    return row;
  }));
  for (const id of ['workbook', 'mode', 'scope-mode', 'scope-positions', 'scope-carousel', 'open', 'back', 'reload', 'settings', 'export', 'remember', 'forget']) $(id).disabled = state.busy || pending;
  $('run').disabled = state.busy || !sheet || pending; $('stop').disabled = !state.busy;
  $('publish').disabled = state.busy || !state.staged || pending || editedPositions !== null;
  $('progress').value = state.progress; $('status').textContent = state.status;
  const logs = state.logs.join('\n');
  if ($('logs').textContent !== logs) { $('logs').textContent = logs; $('logs').scrollTop = $('logs').scrollHeight; }
  try { $('page').textContent = state.page.startsWith('file:') ? 'Synthetic Slate test' : new URL(state.page).hostname === 'slate.amazon.com' ? (state.rememberSignIn ? 'Amazon Slate - remembered session' : 'Amazon Slate - private session') : 'Amazon sign-in - complete login here'; } catch { $('page').textContent = 'Loading Slate'; }
}
async function showError(message) { await window.updater.action('modal', true); $('error-message').textContent = message; if (!$('error-dialog').open) $('error-dialog').showModal(); }
async function act(command, input) {
  const locks = !['stop', 'state', 'export', 'modal', 'invalidate'].includes(command);
  if (locks) { pending = true; if (current) render(current); }
  try {
    const response = await window.updater.action(command, input);
    if (!response.ok) throw Error(response.error);
    if (['workbook','sheet'].includes(command) && response.state.scope.mode === 'all') editedPositions = null;
    render(response.state); return true;
  } catch (error) { await showError(error.message); return false; }
  finally { if (locks) { pending = false; if (current) render(current); } }
}
window.updater.onState(render);
for (const id of ['workbook', 'open', 'back', 'reload', 'stop', 'publish', 'export', 'forget']) $(id).addEventListener('click', () => act(id));
$('remember').addEventListener('change', () => act('remember', $('remember').checked));
$('sheet').addEventListener('change', () => act('sheet', Number($('sheet').value)));
const scopeChanged = async () => {
  const ok = await act('scope', { mode: $('scope-mode').value, positions: $('scope-positions').value, name: $('scope-carousel').value, moveSelected: $('move-selected').checked });
  if (ok) editedPositions = null;
  return ok;
};
for (const id of ['scope-mode', 'scope-carousel', 'move-selected']) $(id).addEventListener('change', scopeChanged);
$('scope-positions').addEventListener('input', () => {
  const firstEdit = editedPositions === null;
  editedPositions = $('scope-positions').value; $('publish').disabled = true;
  if (firstEdit) void act('invalidate');
});
for (const radio of document.querySelectorAll('input[name="mode"]')) radio.addEventListener('change', scopeChanged);
$('run').addEventListener('click', async () => { if (await scopeChanged()) await act('run', document.querySelector('input[name="mode"]:checked').value); });
$('settings').addEventListener('click', async () => { await window.updater.action('modal', true); $('storefront-url').value = current.storefront; $('storefront-dialog').showModal(); });
$('cancel-storefront').addEventListener('click', () => $('storefront-dialog').close());
$('storefront-form').addEventListener('submit', event => { event.preventDefault(); $('storefront-dialog').close(); act('storefront', $('storefront-url').value); });
$('close-error').addEventListener('click', () => $('error-dialog').close());
for (const id of ['storefront-dialog', 'error-dialog']) $(id).addEventListener('close', () => act('modal', false));
act('state');
