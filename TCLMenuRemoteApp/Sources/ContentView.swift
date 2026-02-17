import SwiftUI

struct ContentView: View {
    @ObservedObject var vm: TVViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(vm.connectedHeaderText)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(alignment: .firstTextBaseline) {
                Text("Device")
                    .frame(width: 60, alignment: .leading)

                Picker("", selection: $vm.selectedDeviceId) {
                    Text("Select…").tag(Optional<String>.none)
                    ForEach(vm.devices) { d in
                        Text("\(d.name) (\(d.host))").tag(Optional(d.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(vm.devices.isEmpty)

                Button("Refresh") {
                    vm.refreshDevices()
                }
            }

            Group {
                if !vm.statusText.isEmpty {
                    Text(vm.statusText)
                } else if let status = vm.status {
                    Text("Now: \(status.appDisplayName ?? "Idle")")
                } else {
                    Text("Not connected.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text("Current Volume: \(Int(vm.volumePercent))%\(vm.muted ? " (Muted)" : "")")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Power On") { vm.powerOn() }
                    .disabled(!vm.hasSelection || vm.isWorking)

                Button("Power Off") { vm.powerOff() }
                    .disabled(!vm.hasSelection || vm.isWorking)

                Spacer()
            }

            Divider()

            HStack(alignment: .center, spacing: 10) {
                Text("Volume")
                    .frame(width: 60, alignment: .leading)

                Slider(value: $vm.volumePercent, in: 0...100, step: 1)
                    .disabled(!vm.hasSelection)

                Text("\(Int(vm.volumePercent))%")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Button("-10") { vm.nudgeVolume(deltaPercent: -10) }
                    .disabled(!vm.hasSelection)

                Button("-5") { vm.nudgeVolume(deltaPercent: -5) }
                    .disabled(!vm.hasSelection)

                Button("+5") { vm.nudgeVolume(deltaPercent: 5) }
                    .disabled(!vm.hasSelection)

                Button("+10") { vm.nudgeVolume(deltaPercent: 10) }
                    .disabled(!vm.hasSelection)

                Toggle("Mute", isOn: $vm.muted)
                    .toggleStyle(.switch)
                    .disabled(!vm.hasSelection)
            }

            Divider()

            HStack {
                Button("Quit") { NSApp.terminate(nil) }
                Spacer()
                if vm.isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .onAppear {
            vm.contentViewDidAppear()
            if vm.devices.isEmpty {
                vm.refreshDevices()
            }
        }
        .onChange(of: vm.selectedDeviceId) { _ in
            vm.selectionDidChange()
        }
        .onChange(of: vm.volumePercent) { newValue in
            vm.volumePercentDidChange(newValue)
        }
        .onChange(of: vm.muted) { newValue in
            vm.mutedDidChange(newValue)
        }
    }
}
