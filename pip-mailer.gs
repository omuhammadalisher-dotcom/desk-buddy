/**
 * Pip mailer: lets Lila's pet Pip email you when it needs you, even while Lila is closed.
 * Free, and it runs only in your own Google account. Your watch buzzes because Wearfit Pro
 * passes Gmail notifications to it.
 *
 * Setup:
 * 1. script.google.com > New project. Delete what's there and paste this whole file.
 * 2. In the toolbar pick the function "setup" and press Run. Allow access when asked.
 *    You get a "Pip says hi" email. (This also starts a 10 minute check.)
 * 3. Deploy > New deployment > type Web app. Execute as: Me. Who has access: Anyone.
 *    Deploy and copy the web app URL.
 * 4. In Lila: hold for settings > Pet > paste the URL into "Pip email link" > Test email.
 *
 * Lila only sends: when Pip will next need you, and a one-line message. The first phone
 * that talks to this script becomes the only one it listens to.
 */
const P = PropertiesService.getScriptProperties();
const me = () => Session.getEffectiveUser().getEmail();

function setup() {
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('tick').timeBased().everyMinutes(10).create();
  MailApp.sendEmail(me(), 'Pip says hi 👋', 'Pip can email you now. Next: deploy this script as a web app and paste its link into Lila.');
}

function doPost(e) {
  let req;
  try { req = JSON.parse(e.postData.contents); } catch (x) { return out({ error: 'bad request' }); }
  const known = P.getProperty('SECRET');
  if (!req.secret) return out({ error: 'no secret' });
  if (!known) P.setProperty('SECRET', req.secret);
  else if (known !== req.secret) return out({ error: 'wrong secret (this script already belongs to another phone)' });
  const title = String(req.title || 'Pip needs you').slice(0, 80), msg = String(req.msg || '').slice(0, 300);
  if (req.action === 'test') { MailApp.sendEmail(me(), title, msg); return out({ ok: true }); }
  if (req.action === 'set') {
    const at = Number(req.at) || 0;
    if (!at) { P.deleteProperty('AT'); return out({ ok: true, cleared: true }); }
    P.setProperties({ AT: String(at), TITLE: title, MSG: msg });
    return out({ ok: true, at: at });
  }
  return out({ error: 'unknown action' });
}

function doGet() { return out({ ok: true, hint: 'Pip mailer is running. Lila uses POST.' }); }

/* runs every 10 minutes: send the waiting email once its time has come */
function tick() {
  const at = Number(P.getProperty('AT')) || 0;
  if (!at || Date.now() < at) return;
  P.deleteProperty('AT');
  MailApp.sendEmail(me(), P.getProperty('TITLE') || 'Pip needs you', P.getProperty('MSG') || 'Open Lila.');
}

function out(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }
