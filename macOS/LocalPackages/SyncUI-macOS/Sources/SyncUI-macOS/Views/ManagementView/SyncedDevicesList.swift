//
//  SyncedDevicesList.swift
//
//  Copyright © 2026 DuckDuckGo. All rights reserved.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import AppKit
import SwiftUI
import SwiftUIExtensions
import DesignResourcesKit
import DesignResourcesKitIcons
import os

private let verifyLog = Logger(subsystem: "verify", category: "verify")

private func verifyWindowState() -> String {
    "key=\(NSApp.keyWindow?.title ?? "nil") main=\(NSApp.mainWindow?.title ?? "nil") active=\(NSApp.isActive) mouse=\(NSEvent.mouseLocation)"
}

struct SyncedDevicesList: View {

    let devices: [SyncDevice]

    @State var hoveredDevice: SyncDevice?

    var presentDeviceDetails: ((SyncDevice) async -> Void)?

    var body: some View {
        // swiftlint:disable:next redundant_discardable_let
        let _ = verifyLog.notice("[VERIFY] list body devices=\(devices.map { "\($0.name)/\($0.id)" }, privacy: .public) hovered=\(hoveredDevice?.id ?? "nil", privacy: .public)")
        VStack(spacing: 0) {
            if devices.isEmpty {
                ProgressView()
                    .padding()
            }

            ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                if index > 0 {
                    SyncedDevicesSeparator()
                }
                deviceRow(for: device)
            }
        }
        .onAppear { verifyLog.notice("[VERIFY] list appear \(verifyWindowState(), privacy: .public)") }
        .onDisappear { verifyLog.notice("[VERIFY] list disappear") }
    }

    @ViewBuilder
    private func deviceRow(for device: SyncDevice) -> some View {
        let row = deviceRowContent(for: device)

        if let presentDeviceDetails {
            row.accessibilityAction(named: Text(UserText.currentDeviceDetails)) {
                Task {
                    await presentDeviceDetails(device)
                }
            }
        } else {
            row
        }
    }

    private func deviceRowContent(for device: SyncDevice) -> some View {
        SyncPreferencesRow {
            SyncedDeviceIcon(kind: device.kind)
        } centerContent: {
            HStack {
                Text(device.name)
                if device.isCurrent {
                    Text("(\(UserText.thisDevice))")
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                }
                Spacer()
            }
        } rightContent: {
            deviceAction(for: device)
        }
        .onHover { hovering in
            verifyLog.notice("[VERIFY] onHover \(hovering, privacy: .public) device=\(device.id, privacy: .public) current=\(device.isCurrent, privacy: .public) hasAction=\(presentDeviceDetails != nil, privacy: .public) \(verifyWindowState(), privacy: .public)")
            guard presentDeviceDetails != nil else { return }
            hoveredDevice = hovering ? device : nil
        }
        .modifier(VerifyContinuousHover(deviceID: device.id))
        .background(VerifyFrame(label: "row \(device.id) current=\(device.isCurrent)"))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityIdentifier(for: device))
    }

    private func accessibilityIdentifier(for device: SyncDevice) -> String {
        if device.isCurrent {
            return "SyncSettings.deviceRow.current"
        }
        switch device.kind {
        case .current, .desktop:
            return "SyncSettings.deviceRow.desktop"
        case .mobile, .tablet:
            return "SyncSettings.deviceRow.mobile"
        case .thirdParty:
            return "SyncSettings.deviceRow.thirdParty"
        case .unknown:
            return "SyncSettings.deviceRow.unknown"
        }
    }

    @ViewBuilder
    private func deviceAction(for device: SyncDevice) -> some View {
        if let presentDeviceDetails {
            Button(UserText.currentDeviceDetails) {
                verifyLog.notice("[VERIFY] details button action device=\(device.id, privacy: .public)")
                Task {
                    await presentDeviceDetails(device)
                }
            }
            .background(VerifyFrame(label: "button \(device.id)"))
            .accessibilityHidden(true)
            .visibility(hoveredDevice?.id == device.id ? .visible : .gone)
        }
    }
}

struct SyncedDevicesSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Color(.blackWhite10))
            .frame(height: 1)
            .padding(.init(top: 0, leading: 10, bottom: 0, trailing: 10))
    }
}

struct SyncedDeviceIcon: View {
    var kind: SyncDevice.Kind

    private var image: DesignSystemImage {
        switch kind {
        case .current, .desktop:
            return DesignSystemImages.Glyphs.Size16.deviceLaptop
        case .mobile:
            return DesignSystemImages.Glyphs.Size16.deviceMobile
        case .tablet:
            return DesignSystemImages.Glyphs.Size16.deviceTablet
        case .thirdParty:
            return DesignSystemImages.Glyphs.Size16.globe
        case .unknown:
            return DesignSystemImages.Glyphs.Size16.deviceAll
        }
    }

    private var accessibilityIdentifier: String {
        switch kind {
        case .current, .desktop:
            return "SyncSettings.syncedDevice.desktop"
        case .mobile, .tablet:
            return "SyncSettings.syncedDevice.mobile"
        case .thirdParty:
            return "SyncSettings.syncedDevice.thirdParty"
        case .unknown:
            return "SyncSettings.syncedDevice.unknown"
        }
    }

    var body: some View {
        Image(nsImage: image)
            .accessibilityIdentifier(accessibilityIdentifier)
            .padding(.leading, 8)
    }
}

private struct VerifyFrame: View {
    let label: String

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            Color.clear
                .onAppear { verifyLog.notice("[VERIFY] frame appear \(label, privacy: .public) \(String(describing: frame), privacy: .public)") }
                .onChange(of: frame) { newFrame in verifyLog.notice("[VERIFY] frame change \(label, privacy: .public) \(String(describing: newFrame), privacy: .public)") }
                .onDisappear { verifyLog.notice("[VERIFY] frame disappear \(label, privacy: .public)") }
        }
    }
}

private struct VerifyContinuousHover: ViewModifier {
    let deviceID: String

    func body(content: Content) -> some View {
        if #available(macOS 13.0, *) {
            content.onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    verifyLog.notice("[VERIFY] continuousHover active device=\(deviceID, privacy: .public) at=\(String(describing: location), privacy: .public)")
                case .ended:
                    verifyLog.notice("[VERIFY] continuousHover ended device=\(deviceID, privacy: .public)")
                }
            }
        } else {
            content
        }
    }
}
