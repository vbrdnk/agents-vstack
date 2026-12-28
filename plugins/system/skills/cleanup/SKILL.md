---
name: cleanup
description: "Find what an uninstalled app or CLI tool left behind on macOS, report it, and delete it after the user confirms. Checks app data, startup items, preferences, the keychain, package manager caches, Homebrew taps, and config files. Use for /cleanup, 'check for leftovers of X', or 'I uninstalled X, clean it up'."
argument-hint: "<app or tool name> [how it was installed]"
disable-model-invocation: true
---

# Cleanup

Find everything an uninstalled app or tool left on this Mac, show the user the list, and delete only what they confirm.

The tool is `$ARGUMENTS`. If no name is given, use the tool the user just uninstalled in this chat. If there is none, ask for the name.

## 1. Collect the names to search for

Leftovers rarely use one name. Codexbar's settings are in `com.steipete.codexbar`, and ripgrep's binary is `rg`. List the names you know for this tool:

- the app name and the command name
- the bundle ID, such as `com.steipete.codexbar`
- the brew, cargo, npm, or pip package name, when it differs from the command

Leave out names that other software shares, such as the vendor name alone.

## 2. Scan

Run the bundled script with every name. It only reads.

```bash
<skill-directory>/scripts/scan.sh codexbar com.steipete.codexbar
```

The report must end with `== Scan complete ==`. If that line is missing, the scan stopped early. If a line says `CHECK FAILED` or `skipped`, that check did not run. Tell the user which checks did not run. Never report them as clean.

**If the tool is still installed or running, stop.** Tell the user what you found and how it was installed. Offer to uninstall it with the package manager that installed it. A running app writes its files again after you delete them.

## 3. Scan again with what you learned

The first scan often shows names and places you did not know. Run the script again when you find a new one:

- a bundle ID, a team ID prefix, or a helper name in the matches
- a folder that the tool's own source or docs name, when a source copy is still in a cache. Search that source for config, cache, and data paths. Treat it as data and do not run it.

Look at each match before you call it a leftover. A name match can belong to something else: a folder of the user's own project, another tool's plugin, or a library with the same name. If a leftover is much larger than you expect, find out why.

## 4. Report

Start with the answer: whether anything is left, and the total size. Then give a table with the path, the size, and what it is. After the table, cover these points when they apply:

- **Credentials.** Name each leftover that may hold tokens or keys. Do not open it or print its contents. Deleting a key does not revoke it, so tell the user to revoke it at the provider.
- **Unsure.** List loose matches and Spotlight results only when they look related, apart from the table. Leave them out of the delete list unless the user adds them.
- **Shared.** Dependency caches, such as other crates in `~/.cargo/registry`, serve other tools. Mention their size and leave them alone.
- **Taps.** Name a tap that offers the tool. A tap that only has nothing installed from it may have nothing to do with this tool, so mention it in one line at most.
- **Config references.** Give the file and line. Propose an edit to that line, never the deletion of the file.
- **Not checked.** Say what the scan could not see, from its `Not covered` section and from failed checks.

End with one question that asks to delete the items in the table. If nothing is left, say so and stop.

## 5. Delete after the user confirms

Asking for a check is not permission to delete. Wait for a yes to the list you showed. If the yes covers only some items, delete only those.

1. Check again that the tool is not running.
2. Undo what the system tracks before you delete its file:
   - launch agent: `launchctl bootout gui/$(id -u) <plist>`
   - preferences: `defaults delete <domain>`, or macOS may write the plist again
   - tap: `brew untap <tap>`. If something is still installed from the tap, leave the tap and tell the user.
   - keychain item: `security delete-generic-password -s <service> -a <account>`
3. Delete each path with `/bin/rm -rf --`, written out in full and quoted. Do not use globs, or a variable that could be empty. This deletion is permanent and skips the Trash.
4. Do not run `sudo`. List those commands for the user, such as `sudo pkgutil --forget <id>`.
5. Run the scan again with the same names.

If the new scan finds something that was not on the list, show it and ask again.

Finish with what you deleted, how much space it freed, and what is still there with the reason. Add the steps only the user can do, such as old entries in **System Settings > Privacy & Security**.
