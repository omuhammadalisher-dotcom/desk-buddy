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

## Jarvis mode (control your Windows PC)
1. On the PC, open PowerShell (Start menu, type PowerShell, Enter) and paste:
   `irm https://raw.githubusercontent.com/omuhammadalisher-dotcom/desk-buddy/main/jarvis.ps1 | iex`
2. A window shows a 12-letter pairing code. Type it into the buddy: settings > Jarvis (PC control) > Test my PC.
3. Say "open VS Code", "start my coding setup", "next song", "volume up", "lock my PC".
Only a fixed list of actions can run, commands are signed with your code, and sleep/shutdown/restart need a yes first. It starts by itself with Windows. Commands travel through ntfy.sh on a secret channel made from your code.

## Daily rhythm (v43)
Lila gently reminds you to take a break (after 50 min at the desk), drink water (every 90 min) and does an evening check-in at 21:00 that is saved to your journal and Notion. Change the times, quiet hours or turn each one off in settings under Daily rhythm, or just ask Lila. Break and water nudges need "Eyes that see you" so Lila knows you're at the desk. With Jarvis, the PC also tells her which coding apps are open.

## More Jarvis (v45)
Run the Jarvis setup line on your PC again once to get these:
- **Focus mode:** "focus for 45 minutes with lo-fi". Lila asks first, then closes apps from your focus list (only apps on a fixed safe list, closed like clicking X so unsaved work prompts you), plays lo-fi on YouTube and sets a timer. Nudges pause while you focus. She can't close single browser tabs or block websites.
- **Play on YouTube:** "play lofi girl on YouTube" or, after a YouTube search, "play the first one". The PC reads the normal YouTube search page, picks the top video and opens it. It can't pick the 2nd or 3rd result or click inside pages.
- **Browser tabs:** "close the tab", "new tab", "next tab", "previous tab", "reopen the tab". Jarvis brings your browser (Chrome, Edge, Firefox, Brave or Opera) to the front and presses its normal shortcut (like Ctrl+W). It can't read tabs or close a tab by name.
- **Recent projects:** "what was I working on?" / "open desk-buddy". Reads VS Code's own recent-folders list and only opens folders on it.
- The v44 "look at my PC screen" feature was removed: Windows Defender blocked the helper because screen capture plus upload looks like spyware. Show the screen to the phone camera instead.
