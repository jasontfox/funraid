# Notifications design critique

- **Data semantics, major.** Unraid can omit unreadable files and replace invalid records with a warning. Explain what the app can detect and that it shows the returned page.
- **Structure, major.** Make the mitigations for untrusted message content, payload size, and inconsistent counts explicit. A reported link concern was checked against the worktree. The source links already resolve under Funraid.
- **Style, major.** Compare unread state before and after opening without changing records, and clarify the partial versus failed list.
