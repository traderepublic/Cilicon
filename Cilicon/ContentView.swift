import AppKit
import SwiftUI
import Virtualization

struct ContentView: View {
    private static let logBottomID = "log-bottom"

    @ObservedObject
    var vmManager: VMManager
    let title: String
    let config: Config
    let progressFormatter: NumberFormatter = {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .percent
        numberFormatter.minimumFractionDigits = 2
        return numberFormatter
    }()

    @ObservedObject
    var logger = SSHLogger.shared

    init(config: Config) {
        self.vmManager = VMManager(config: config)
        self.config = config
        self.title = "Cilicon"
    }

    var body: some View {
        VStack {
            switch vmManager.vmState {
            case let .running(vm):
                VirtualMachineView(virtualMachine: vm).onAppear {
                    Task {
                        try await vmManager.start(vm: vm)
                    }
                }
                ScrollViewReader { scrollViewProxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            Text(logger.attributedLog)
                                .frame(width: 800, alignment: .leading)
                                .textSelection(.enabled)
                            Color.clear
                                .frame(height: 1)
                                .id(Self.logBottomID)
                        }
                    }
                    .onAppear {
                        scrollViewProxy.scrollTo(Self.logBottomID, anchor: .bottom)
                    }
                    .onChange(of: logger.lastPublishedLineID) { _ in
                        scrollViewProxy.scrollTo(Self.logBottomID, anchor: .bottom)
                    }
                }
            case let .failed(errorDescription):
                Text(errorDescription)
            case .initializing:
                Text("Initializing")
            case .copying:
                Text("Copying Image")
            case .provisioning:
                Text("Provisioning Image")
            case .copyingFromVolume:
                Text("Copying image from external volume")
            case let .downloading(text, progress):
                let fProgress = self.progressFormatter.string(from: NSNumber(value: progress))!
                VStack {
                    Text("Downloading \(text) - \(fProgress)")
                    ProgressView(value: progress).frame(width: 500, alignment: .center)
                }
            case .legacyWarning:
                Text("The Bundle you have selected is in the legacy format. Do you want to convert it?")
                Button("Yes Please", action: vmManager.upgradeImageFromLegacy)
            case .legacyUpgradeFailed:
                Text("Upgrade from legacy VM failed")
            }
        }
        .navigationTitle(title + " - " + vmManager.ip)
        .onAppear(perform: start)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification), perform: { [vmManager] _ in
            try? vmManager.cleanup()
        })
    }

    func start() {
        Task {
            try await vmManager.setupAndRunVM()
        }
    }
}
