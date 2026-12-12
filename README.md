# Desk buddy

An animated, talking desk companion that runs in a phone's browser. Tap to talk, double tap to tickle, hold for settings.

- Voice in and out use the phone's built-in speech (Chrome on Android).
- The AI brain uses a free API key (Groq or Google Gemini) that you paste into settings. The key is stored only on your phone, never in this repo.
- Works without a key for time, date, timers, eye colours and moods.

Open the GitHub Pages link on the phone in Chrome, then use "Add to Home screen" to install it as a full-screen app.

## Connect Notion (free)

Notion doesn't allow web pages to call it directly, so the buddy talks to a tiny script in your own Google account, and that script talks to Notion. Your Notion key lives only in that script.

1. In Notion, go to Settings > Connections > Develop or manage integrations (notion.so/profile/integrations). Make a new **internal** integration called Buddy and copy its secret.
2. Make a Notion page called **Buddy** (journal, plans and to-dos land here). On that page and any page you want the buddy to read, open ••• > Connections and add Buddy.
3. Go to script.google.com, make a New project, delete what's there, and paste in `notion-bridge.gs` from this repo.
4. Project Settings (gear) > Script Properties, add:
   - `NOTION_TOKEN`: the integration secret from step 1
   - `BUDDY_PAGE`: the link of your Buddy page
   - `BUDDY_SECRET`: the secret shown in the buddy's settings (tap Copy secret)
5. Deploy > New deployment > type **Web app**. Execute as: **Me**. Who has access: **Anyone**. Deploy, allow access, and copy the web app URL.
6. In the buddy's settings, paste the URL under Notion and tap **Test Notion**.
