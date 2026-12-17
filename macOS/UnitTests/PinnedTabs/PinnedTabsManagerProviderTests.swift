//
//  PinnedTabsManagerProviderTests.swift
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

import XCTest
import Combine
@testable import DuckDuckGo_Privacy_Browser

final class PinnedTabsManagerProviderTests: XCTestCase {

    private var provider: PinnedTabsManagerProvider!
    private var tabsPreferences: TabsPreferences!
    private var sharedManager: PinnedTabsManager!
    private var cancellables: Set<AnyCancellable> = []

    @MainActor
    override func setUp() {
        let windows = WindowControllersManagerMock()
        tabsPreferences = TabsPreferences(persistor: MockTabsPreferencesPersistor(), windowControllersManager: windows)
        sharedManager = PinnedTabsManager()
        provider = PinnedTabsManagerProvider(sharedPinnedTabsManager: sharedManager)
        provider.tabsPreferences = tabsPreferences
        provider.windowControllersManager = windows
    }

    override func tearDown() {
        cancellables.removeAll()
        provider = nil
        tabsPreferences = nil
        sharedManager = nil
    }

    func test_providerReturnsSameModeAsTabsPreferences() {
        tabsPreferences.pinnedTabsMode = .shared
        XCTAssertEqual(provider.pinnedTabsMode, .shared)
        tabsPreferences.pinnedTabsMode = .separate
        XCTAssertEqual(provider.pinnedTabsMode, .separate)
    }

    func test_WhenSettingChanged_ThenPublisherEmitsValue() {
        let expectation = expectation(description: "Publisher emits value")
        provider.settingChangedPublisher
            .sink { expectation.fulfill() }
            .store(in: &cancellables)

        tabsPreferences.pinnedTabsMode = .shared

        wait(for: [expectation], timeout: 1.0)
    }

    @MainActor
    func test_WhenNoTabsExist_ThenArePinnedTabsEmptyReturnsTrueForShared() {
        tabsPreferences.pinnedTabsMode = .shared
        XCTAssertTrue(provider.arePinnedTabsEmpty)
    }

    @MainActor
    func test_WhenNoTabsExist_ThenArePinnedTabsEmptyReturnsTrueForSeparate() {
        tabsPreferences.pinnedTabsMode = .separate
        XCTAssertTrue(provider.arePinnedTabsEmpty)
    }

    @MainActor
    func test_WhenGettingNewPinnedTabsManagerInSharedModeWithoutMigration_ThenReturnsSharedManager() {
        tabsPreferences.pinnedTabsMode = .shared
        let tabCollectionViewModel = TabCollectionViewModel(tabCollection: TabCollection(), pinnedTabsManagerProvider: provider)

        let manager = provider.getNewPinnedTabsManager(shouldMigrate: false, tabCollectionViewModel: tabCollectionViewModel)

        XCTAssertNotNil(manager)
        XCTAssert(manager === sharedManager)
    }

    @MainActor
    func test_WhenGettingNewPinnedTabsManagerInSeparateModeWithoutMigration_ThenReturnsNewInstance() {
        tabsPreferences.pinnedTabsMode = .separate
        let tabCollectionViewModel = TabCollectionViewModel(tabCollection: TabCollection(), pinnedTabsManagerProvider: provider)

        let manager = provider.getNewPinnedTabsManager(shouldMigrate: false, tabCollectionViewModel: tabCollectionViewModel)

        XCTAssertNotNil(manager)
        XCTAssert(manager !== sharedManager)
        XCTAssertFalse(provider.currentPinnedTabManagers.contains { $0 === manager })
    }
}
