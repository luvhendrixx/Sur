# Wi-Fi password prompt test

Preview `WifiPasswordWindow.qml` on its own, without touching NetworkManager.

```sh
./run.sh
```

- Type any password — it is masked with bullets.
- Tick **Show password** to reveal the text; untick it to mask it again.
- **Join** / Return records a sanitised event in the log and shows a test message (nothing is joined).
- **Cancel** / Escape exits.

The password itself and its length are never printed or written to disk. Useful
events go to `~/.local/state/macbar/logs/wifi-test.log` (and Quickshell's log).
