# Funraid

Funraid is a native iPhone app for monitoring and managing an Unraid server over trusted HTTPS. It requires **iOS 26 or later** and **Unraid 7.4.0 or later**.

## Run on an iPhone

To build and install Funraid for personal use, follow these steps.

1. Get the source from [GitHub Releases](https://github.com/jasontfox/funraid/releases) and open `Funraid.xcodeproj` in Xcode with an iOS 26 SDK.
2. Select your signing team for the Funraid app target. Choose your connected iPhone as the destination and run the shared **Funraid** scheme to install the app.
3. In Unraid, open **Settings → Management Access** for the server’s trusted HTTPS address and create an API key with read access to **Array** and **Vars**. Use the server’s Tailscale HTTPS address while your iPhone is connected to the same tailnet, or use a trusted LAN HTTPS address when connected locally.
4. Enter the HTTPS address and key in Funraid and tap **Connect** to verify and save the connection.

## What you can do

- **Monitor storage.** See array status, attached drives, disk space and errors, boot devices, and recent parity checks. Open **Dashboard → Storage → Array Management** for array mode and disk activity. On eligible arrays running Unraid 7.4.1, you can stop an idle array in Normal mode and start, pause, resume a non-correcting parity check, or cancel a check. Confirm each action individually. **Write corrections to parity** starts off for each new check. Array Management is read-only on 7.4.0. Use **Array Operation** in the Unraid WebGUI to start the array, resume a correcting check, or use a control that is unavailable in Funraid.
- **Manage Docker containers.** See running and stopped containers, check update and autostart status, and start, stop, or update individual containers with Docker update access. If Funraid cannot confirm an update, check the container in the Unraid WebGUI before retrying. **Open Web UI** uses the container’s reported address, which may require LAN access or a Tailscale subnet route.
- **Review notifications.** Swipe right on an unread notification to archive it. Swipe left on an archived notification and tap **Mark Unread** to restore it. Both actions require Notifications update access.
- **Inspect the server.** Check uptime, CPU and memory use, shares, installed plugins, VM power states, network and services, UPS readings, and recent syslog lines. Review server settings and Unraid Connect remote access details where available. Change the WebGUI theme under **Server Settings → WebGUI**.
- **Report errors.** Tap **Diagnostics** on the Dashboard or **Report error** when offered. Review the app version and build, iOS version, and recent handled failures before composing an email to `funraid.dev@gmail.com`. You can also copy the report and address for another email app. Funraid sends nothing automatically and keeps the history only in memory until you change or remove the saved connection or the app process ends.

If a screen or action needs more access, create a replacement key under **Settings → Management Access → API Keys** in Unraid. Include Array and Vars read access and the permissions for the features you use. In Funraid, open **Connection Settings**, enter it in **New API key**, and tap **Save connection**. [API permissions by feature](ARCHITECTURE.md#api-permissions)

## Optional Unraid API workaround

If the Unraid WebGUI shows current array or parity activity while Funraid keeps showing old values after a refresh, affected Unraid API builds can miss server state-file changes. The optional server-side patch enables polling for those changes. [Compatibility, setup, and rollback](scripts/unraid-api-polling-patch/README.md)

## Development

Start with the [contributor guide](CONTRIBUTING.md). See the [architecture](ARCHITECTURE.md) for API permissions and the [internal TestFlight guide](docs/internal-testflight.md) for project delivery.
