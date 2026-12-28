# UniOS from Telegram

App "Telegram". Your own bots, up to eight; each takes commands, or is only the phone's clipboard.

## Making a bot

1. In Telegram open **@BotFather**, send `/newbot`, choose a name and an address that ends in `bot`. It answers with a key.
2. In UniOS open **Telegram** > **Add a bot for commands** (or **as clipboard**) and paste the key there. Nowhere else: whoever has the key can read what is sent to the bot.
3. Press **Open in Telegram**, then **Start**. The bot says that it belongs to you.

## What to write

A sentence, a QUI command (doc/qui.md), the exact name of an app or action, or a command from `/help`.
A picture or file is saved in the folder `telegram`.

## Voice messages become text

1. Open your channel or group in Telegram, add your bot, and make it an **administrator**. In a channel allow it to post messages.
   A bot that was there before: take it out and add it again, so that it learns who put it there.
2. Send a voice message. The text comes into the same chat, in your own words.
3. `/voices`, written to the bot itself, shows the chats, what is waiting and where the copies are. There you can also switch on that each voice is
   deleted from the chat once its text is there (allow the bot to delete messages for that). It is off until you switch it on.

In a group only your own voice messages are looked at, in a channel all new ones, and what you send to the bot itself. The copies are on the
phone in `telegram/.voices`, which Files does not show.

For good Persian put the file `UniOS-persianSpeech-….bin` into the phone's Download folder. Without it the small speech model inside
UniOS does it, with many mistakes. The model is givia/whisper-large-v3-turbo-persian (CC-BY-4.0), as `ggml-persian-v3-turbo.bin`
made smaller with whisper.cpp's `whisper-quantize … q4_0`.

Nothing is sent to a speech service: the phone writes it down itself. It does so while UniOS runs; what came meanwhile is fetched at the next start,
but Telegram keeps new messages for a bot only 24 hours.

## Parts

- `frontend/apps/kos/telegrambot.lua`: what a message means, who is obeyed, what is asked first. Pure Lua.
- `frontend/apps/kos/telegramnet.lua`: calls in a process of their own, with a checked certificate.
- `frontend/apps/kos/voicefile.lua`: a sound file to text, by the launcher (`voice/FileText.kt`).
- `plugins/telegram.koplugin`: the window, the file with the keys, what a bot can do on this device.
- Other programs send a text to the bots with the event `TelegramSay`.
- Behaviour and cases: `functions/telegramBot.function`.

## Not tried yet

The real Telegram, and Android: whether it goes on listening when UniOS is in the background or the screen is off.
Messages to a bot are not end-to-end encrypted; Telegram can read them.
