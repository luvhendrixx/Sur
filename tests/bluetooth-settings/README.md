# Bluetooth settings window test

Preview `BluetoothSettingsWindow.qml` on its own with sample devices; nothing
touches `bluetoothctl`.

```sh
./run.sh
```

- Toggle the header switch to see the "Bluetooth is off" state.
- **Connect** / **Disconnect** / **Pair** / **Forget** (click twice to confirm) simulate the busy state and update the list.
- **Scan** runs a short simulated discovery pass.
- **Done** / Escape exits.
