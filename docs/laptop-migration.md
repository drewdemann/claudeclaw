# ClaudeClaw: Laptop Migration Checklist

One-page guide for moving ClaudeClaw to a new Mac. Estimated time: 30-60 min.

---

## On the OLD laptop

### 1. Stop the service
```bash
launchctl unload ~/Library/LaunchAgents/com.claudeclaw.*.plist
```

### 2. Snapshot everything that matters
```bash
cd ~  # or wherever claudeclaw lives
PROJECT=$(cd claudeclaw && git rev-parse --show-toplevel)

tar -czf ~/claudeclaw-migration.tar.gz \
  -C "$(dirname "$PROJECT")" "$(basename "$PROJECT")/.env" \
  -C "$(dirname "$PROJECT")" "$(basename "$PROJECT")/store" \
  -C "$(dirname "$PROJECT")" "$(basename "$PROJECT")/logs" \
  -C "$HOME" ".claudeclaw" \
  -C "$HOME" ".claude"
```

What's in there:
- `.env` — every API key and token
- `store/claudeclaw.db` — memories, conversation history, scheduled + mission tasks
- `~/.claudeclaw/` — your personalised CLAUDE.md and agent configs
- `~/.claude/` — Claude Code login + global skills
- `logs/` — optional, only if you want history

### 3. Note your Google OAuth file paths
```bash
grep -E "GOOGLE_CREDS|GMAIL_TOKEN|GCAL_TOKEN" .env
```
If they point outside the project dir, tar those too.

### 4. Move the tarball
AirDrop, scp, or USB. ~50-500MB depending on DB size.

---

## On the NEW Mac

### 1. Prereqs (Homebrew first)
```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
brew install node git ffmpeg whisper-cpp
npm i -g @anthropic-ai/claude-code
```

### 2. Pull the code
```bash
git clone https://github.com/earlyaidopters/claudeclaw.git
cd claudeclaw
```

### 3. Restore the snapshot
```bash
tar -xzf ~/claudeclaw-migration.tar.gz -C ~/
# .env, store/, and logs/ land back inside claudeclaw/
# .claudeclaw/ and .claude/ land in $HOME
```

### 4. Clean install (forces native rebuild for Apple Silicon)
```bash
rm -rf node_modules package-lock.json
npm install
npm run build
```

### 5. Verify Claude login carried over
```bash
claude --version
claude  # should not prompt for login. If it does: claude login
```

### 6. Smoke test in the foreground
```bash
npm start
```
Send a Telegram message to your bot. Confirm it replies.

**Watch the Mac screen during this run.** macOS will pop up permission dialogs (Contacts, Calendar, Files, Automation). Click Allow on every one or the bot hangs silently.

### 7. Install the background service
```bash
bash scripts/install-launchd.sh
```
This generates the plist with correct paths and loads it. Bot now auto-starts on login and auto-restarts on crash.

### 8. Confirm it's running
```bash
launchctl list | grep claudeclaw
tail -f logs/*.log
```

---

## Optional extras (only if you used them)

| Feature | Setup |
|---------|-------|
| Whisper local STT | `whisper-cpp --download-model small` |
| Kokoro local TTS | `docker run -d --name kokoro-tts -p 8880:8880 ghcr.io/remsky/kokoro-fastapi` |
| WhatsApp bridge | First run will show a QR code, scan it from your phone |

---

## Gotchas

- **Intel → Apple Silicon**: `better-sqlite3` and `whisper-cpp` are native. Step 4's clean install handles it. Skipping the `rm -rf node_modules` will give you cryptic arch errors.
- **Permission popups**: if the bot is silent after step 6, check System Settings → Privacy & Security. Node needs access to whatever skill is failing.
- **Telegram chat ID** stays the same. Bot token stays the same. No reconfiguring needed.
- **Google OAuth tokens** sometimes expire on machine change. If gmail/gcal skills fail, re-run the auth flow from those skill docs.
- **DB lock errors** on first start usually mean an old launchd agent is still running. `launchctl list | grep claudeclaw` and unload anything stale.

---

## Rollback

The old laptop is untouched. If something breaks on the new Mac, plug the old one back in and `launchctl load` the plist again. Nothing in this process is destructive until you wipe the old machine.
