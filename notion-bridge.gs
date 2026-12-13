/**
 * Desk buddy <-> Notion bridge (free, runs in your own Google account).
 *
 * Why this exists: Notion does not let web pages talk to it directly, so this tiny
 * Google Apps Script sits in between. Your Notion key is stored here, in Google's
 * Script Properties, and never on the phone or in the public repo.
 *
 * Setup (see README): put NOTION_TOKEN, BUDDY_SECRET and BUDDY_PAGE in
 * Project Settings > Script Properties, then Deploy > New deployment > Web app,
 * Execute as: Me, Who has access: Anyone. Paste the web app URL and the secret
 * into the buddy's settings.
 */
const P = PropertiesService.getScriptProperties();
const NOTION_VERSION = '2025-09-03';

function doPost(e) {
  let req;
  try { req = JSON.parse(e.postData.contents); } catch (x) { return out({ error: 'bad request' }); }
  if (!req.secret || req.secret !== P.getProperty('BUDDY_SECRET')) return out({ error: 'wrong secret' });
  try {
    switch (req.action) {
      case 'ping': return out(ping());
      case 'search': return out(search(String(req.query || '')));
      case 'read': return out(read(String(req.id || '')));
      case 'append': return out(append(String(req.text || ''), req.kind, req.id));
      case 'claude_list': return out(claudeList());
      case 'delete_blocks': return out(deleteBlocks(req.ids || []));
    }
    return out({ error: 'unknown action' });
  } catch (err) {
    return out({ error: String(err && err.message || err) });
  }
}

function doGet() { return out({ ok: true, hint: 'Desk buddy bridge is running. Use POST.' }); }

function out(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}

function api(method, path, body) {
  const token = P.getProperty('NOTION_TOKEN');
  if (!token) throw new Error('NOTION_TOKEN is not set in Script Properties');
  const r = UrlFetchApp.fetch('https://api.notion.com/v1/' + path, {
    method: method,
    contentType: 'application/json',
    muteHttpExceptions: true,
    headers: { Authorization: 'Bearer ' + token, 'Notion-Version': NOTION_VERSION },
    payload: body ? JSON.stringify(body) : undefined,
  });
  const j = JSON.parse(r.getContentText() || '{}');
  if (r.getResponseCode() >= 300) throw new Error(j.message || ('Notion error ' + r.getResponseCode()));
  return j;
}

function titleOf(page) {
  const props = page.properties || {};
  for (const k in props) {
    if (props[k].type === 'title') return (props[k].title || []).map(t => t.plain_text).join('');
  }
  return (page.title || []).map(t => t.plain_text).join('') || 'Untitled';
}

function ping() {
  const me = api('get', 'users/me');
  const page = P.getProperty('BUDDY_PAGE');
  let pageTitle = null;
  if (page) pageTitle = titleOf(api('get', 'pages/' + cleanId(page)));
  return { ok: true, bot: me.name || 'integration', buddyPage: pageTitle };
}

function search(query) {
  const j = api('post', 'search', { query: query, page_size: 8, filter: { property: 'object', value: 'page' } });
  return { results: (j.results || []).map(p => ({ id: p.id, title: titleOf(p), edited: p.last_edited_time })) };
}

function textOf(b) {
  const d = b[b.type] || {};
  const t = (d.rich_text || []).map(x => x.plain_text).join('');
  switch (b.type) {
    case 'heading_1': return '# ' + t;
    case 'heading_2': return '## ' + t;
    case 'heading_3': return '### ' + t;
    case 'to_do': return (d.checked ? '[x] ' : '[ ] ') + t;
    case 'bulleted_list_item': case 'numbered_list_item': return '- ' + t;
    case 'child_page': return '(page) ' + (d.title || '');
    case 'code': return '```' + t + '```';
    default: return t;
  }
}

function read(id) {
  id = cleanId(id);
  if (!/^[0-9a-f]{32}$/.test(id)) {
    const found = search(id).results[0];
    if (!found) return { error: 'No page found' };
    id = cleanId(found.id);
  }
  const page = api('get', 'pages/' + id);
  const lines = [];
  let cursor;
  do {
    const j = api('get', 'blocks/' + id + '/children?page_size=100' + (cursor ? '&start_cursor=' + cursor : ''));
    (j.results || []).forEach(b => { const t = textOf(b); if (t) lines.push(t); });
    cursor = j.has_more ? j.next_cursor : null;
  } while (cursor && lines.length < 300);
  let text = lines.join('\n');
  if (text.length > 6000) text = text.slice(0, 6000) + '\n...(cut)';
  return { title: titleOf(page), text: text };
}

function append(text, kind, id) {
  const target = cleanId(id || P.getProperty('BUDDY_PAGE') || '');
  if (!target) throw new Error('BUDDY_PAGE is not set');
  const rich = [{ type: 'text', text: { content: text.slice(0, 1900) } }];
  const stamp = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm');
  let block;
  if (kind === 'todo') block = { object: 'block', type: 'to_do', to_do: { rich_text: rich, checked: false } };
  else block = { object: 'block', type: 'paragraph', paragraph: { rich_text: [{ type: 'text', text: { content: stamp + (kind ? ' (' + kind + ')' : '') + ': ' }, annotations: { bold: true } }].concat(rich) } };
  api('patch', 'blocks/' + target + '/children', { children: [block] });
  return { ok: true };
}

// Lila's requests for Claude on the Buddy page, so she can tidy away the ones that are done.
function claudeList() {
  const page = cleanId(P.getProperty('BUDDY_PAGE') || '');
  if (!page) throw new Error('BUDDY_PAGE is not set');
  const items = []; let cursor;
  do {
    const j = api('get', 'blocks/' + page + '/children?page_size=100' + (cursor ? '&start_cursor=' + cursor : ''));
    (j.results || []).forEach(b => { const t = textOf(b); if (/\((done )?for Claude\)/.test(t)) items.push({ id: b.id, created: b.created_time, text: t.slice(0, 1500) }); });
    cursor = j.has_more ? j.next_cursor : null;
  } while (cursor && items.length < 300);
  return { items: items };
}
// Safety: only removes blocks that sit directly on the Buddy page AND are marked "(for Claude)" or "(done for Claude)".
// Removed blocks go to Notion's trash for the page (undo / page history), nothing else is touched.
function deleteBlocks(ids) {
  const page = cleanId(P.getProperty('BUDDY_PAGE') || '');
  let removed = 0, skipped = 0;
  ids.slice(0, 50).forEach(id => {
    try {
      const b = api('get', 'blocks/' + cleanId(id));
      const parent = b.parent && cleanId(b.parent.page_id || '');
      if (parent !== page || !/\((done )?for Claude\)/.test(textOf(b))) { skipped++; return; }
      api('delete', 'blocks/' + cleanId(id)); removed++;
    } catch (e) { skipped++; }
  });
  return { ok: true, removed: removed, skipped: skipped };
}

function cleanId(s) {
  s = String(s || '').trim();
  const m = s.match(/[0-9a-f]{32}|[0-9a-f-]{36}/i);
  return m ? m[0].replace(/-/g, '').toLowerCase() : s;
}
