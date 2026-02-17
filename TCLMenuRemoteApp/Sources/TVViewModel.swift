import Foundation

@MainActor
final class TVViewModel: ObservableObject {
    @Published var devices: [TVDevice] = []
    @Published var selectedDeviceId: String? = nil

    @Published var status: TVStatus? = nil
    @Published var statusText: String = "Not connected."

    @Published var volumePercent: Double = 0
    @Published var muted: Bool = false

    @Published var isWorking: Bool = false

    private var suppressVolumeWriteback = false
    private var pendingVolumeTask: Task<Void, Never>? = nil
    private var lastSelectedHost: String? = nil

    var hasSelection: Bool { selectedDevice != nil }

    var connectedHeaderText: String {
        guard let st = status else { return "Not connected." }
        let name = st.name ?? selectedDevice?.name ?? "Device"
        let host = st.host ?? selectedDevice?.host ?? "?"
        return "Connected: \(name) (\(host))"
    }

    private var selectedDevice: TVDevice? {
        guard let id = selectedDeviceId else { return nil }
        return devices.first(where: { $0.id == id })
    }

    init() {
        selectedDeviceId = UserDefaults.standard.string(forKey: "tclmenuremote.selectedDeviceId")
        lastSelectedHost = UserDefaults.standard.string(forKey: "tclmenuremote.selectedHost")
        refreshDevices()
    }

    func refreshDevices() {
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                let previousSelection = selectedDeviceId
                let firstPass = try await TVControl.listDevices(timeoutSeconds: 2.5)
                let list: [TVDevice]
                if firstPass.isEmpty {
                    // mDNS/Cast discovery can miss first pass when app just launched.
                    list = try await TVControl.listDevices(timeoutSeconds: 4.5)
                } else {
                    list = firstPass
                }
                devices = list.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })

                var desiredSelection = previousSelection
                if let sel = desiredSelection, !devices.contains(where: { $0.id == sel }) {
                    desiredSelection = nil
                }
                if desiredSelection == nil {
                    // Best-effort auto select: last host -> single device -> first device.
                    if let host = lastSelectedHost, let d = devices.first(where: { $0.host == host }) {
                        desiredSelection = d.id
                    } else if devices.count == 1 {
                        desiredSelection = devices[0].id
                    } else {
                        desiredSelection = devices.first?.id
                    }
                }

                selectedDeviceId = desiredSelection

                // Avoid double-refresh: selection changes are handled by the view's onChange.
                if previousSelection != desiredSelection {
                    return
                }

                if let d = selectedDevice {
                    persistSelection(d)
                    try await refreshStatus(host: d.host)
                } else {
                    status = nil
                    statusText = devices.isEmpty ? "No Cast devices found." : "Select a device."
                }
            } catch {
                status = nil
                statusText = "Error: \(error.localizedDescription)"
            }
        }
    }

    func selectionDidChange() {
        guard let d = selectedDevice else {
            status = nil
            statusText = devices.isEmpty ? "No Cast devices found." : "Select a device."
            return
        }
        persistSelection(d)
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                try await refreshStatus(host: d.host)
            } catch {
                status = nil
                statusText = "Error: \(error.localizedDescription)"
            }
        }
    }

    func volumePercentDidChange(_ newValue: Double) {
        guard !suppressVolumeWriteback, let host = selectedDevice?.host else { return }
        scheduleSetVolume(host: host, percent: newValue)
    }

    func mutedDidChange(_ newValue: Bool) {
        guard !suppressVolumeWriteback, let host = selectedDevice?.host else { return }
        Task { await setMute(host: host, muted: newValue) }
    }

    func nudgeVolume(deltaPercent: Double) {
        let newValue = max(0, min(100, volumePercent + deltaPercent))
        volumePercent = newValue
    }

    func powerOn() {
        guard let host = selectedDevice?.host else { return }
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                statusText = "Powering on…"
                _ = try await TVControl.setPower(host: host, state: "on", timeoutSeconds: 4.0)
                try? await Task.sleep(nanoseconds: 700_000_000)
                try await refreshStatus(host: host)
            } catch {
                statusText = "Error: \(error.localizedDescription)"
            }
        }
    }

    func powerOff() {
        guard let host = selectedDevice?.host else { return }
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                statusText = "Powering off…"
                _ = try await TVControl.setPower(host: host, state: "off", timeoutSeconds: 4.0)
                status = nil
                statusText = "Power off sent."
            } catch {
                statusText = "Error: \(error.localizedDescription)"
            }
        }
    }

    private func persistSelection(_ d: TVDevice) {
        lastSelectedHost = d.host
        UserDefaults.standard.set(d.id, forKey: "tclmenuremote.selectedDeviceId")
        UserDefaults.standard.set(d.host, forKey: "tclmenuremote.selectedHost")
    }

    private func refreshStatus(host: String) async throws {
        let st = try await TVControl.status(host: host, timeoutSeconds: 2.5)
        status = st
        statusText = ""

        suppressVolumeWriteback = true
        if let level = st.volumeLevel {
            volumePercent = max(0, min(100, level * 100.0))
        }
        if let m = st.volumeMuted {
            muted = m
        }
        Task { @MainActor in
            // Let SwiftUI's onChange callbacks see suppressVolumeWriteback=true for this update cycle.
            suppressVolumeWriteback = false
        }
    }

    private func scheduleSetVolume(host: String, percent: Double) {
        pendingVolumeTask?.cancel()
        pendingVolumeTask = Task {
            // Debounce slider drags.
            try? await Task.sleep(nanoseconds: 250_000_000)
            await setVolume(host: host, percent: percent)
        }
    }

    private func setVolume(host: String, percent: Double) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let st = try await TVControl.setVolume(host: host, percent: percent, timeoutSeconds: 3.0)
            status = st
            statusText = ""
            if let level = st.volumeLevel {
                suppressVolumeWriteback = true
                volumePercent = max(0, min(100, level * 100.0))
                Task { @MainActor in
                    suppressVolumeWriteback = false
                }
            }
            if let m = st.volumeMuted {
                suppressVolumeWriteback = true
                muted = m
                Task { @MainActor in
                    suppressVolumeWriteback = false
                }
            }
        } catch {
            statusText = "Error: \(error.localizedDescription)"
        }
    }

    private func setMute(host: String, muted: Bool) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let st = try await TVControl.setMute(host: host, muted: muted, timeoutSeconds: 3.0)
            status = st
            statusText = ""
            if let m = st.volumeMuted {
                suppressVolumeWriteback = true
                self.muted = m
                Task { @MainActor in
                    suppressVolumeWriteback = false
                }
            }
            if let level = st.volumeLevel {
                suppressVolumeWriteback = true
                volumePercent = max(0, min(100, level * 100.0))
                Task { @MainActor in
                    suppressVolumeWriteback = false
                }
            }
        } catch {
            statusText = "Error: \(error.localizedDescription)"
        }
    }
}
