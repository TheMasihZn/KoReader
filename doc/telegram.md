# UniOS from Telegram

App "Telegram". Your own bots, up to eight; each takes commands, or is only the phone's clipboard.

## Making a bot

1. In Telegram open **@BotFather**, send `/newbot`, choose a name and an address that ends in `bot`. It answers with a key.
2. In UniOS open **Telegram** > **Add a bot for commands** (or **as clipboard**) and paste the key there. Nowhere else: whoever has the key can read what is sent to the bot.
3. Press **Open in Telegram**, then **Start**. The bot says that it belongs to you.

## What to write

A sentence, a QUI command (doc/qui.md), the exact name of an app or action, or a command from `/help`.
A picture or file is saved in the folder `telegram`.

## Parts

- `frontend/apps/kos/telegrambot.lua`: what a message means, who is obeyed, what is asked first. Pure Lua.
- `frontend/apps/kos/telegramnet.lua`: calls in a process of their own, with a checked certificate.
- `plugins/telegram.koplugin`: the window, the file with the keys, what a bot can do on this device.
- Other programs send a text to the bots with the event `TelegramSay`.
- Behaviour and cases: `functions/telegramBot.function`.

## Not tried yet

The real Telegram, and Android: whether it goes on listening when UniOS is in the background or the screen is off.
Messages to a bot are not end-to-end encrypted; Telegram can read them.
