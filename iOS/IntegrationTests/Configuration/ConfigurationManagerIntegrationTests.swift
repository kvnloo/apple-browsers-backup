//
//  ConfigurationManagerIntegrationTests.swift
//  DuckDuckGo
//
//  Copyright © 2025 DuckDuckGo. All rights reserved.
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

import BrowserServicesKit
@testable import Configuration
@testable import DuckDuckGo
@_spi(Testing) import Persistence
import PrivacyConfig
import PrivacyConfigTestsUtils
import XCTest

final class ConfigurationManagerIntegrationTests: XCTestCase {

    func testTdsAreFetchedFromURLBasedOnPrivacyConfigExperiment() async throws {
        let embedded = PrivacyConfigTestsUtils.MockEmbeddedDataProvider(data: Data(#"{"features":{}}"#.utf8), etag: "embedded")
        let privacy = PrivacyConfigurationManager(fetchedETag: nil,
                                                  fetchedData: nil,
                                                  embeddedDataProvider: embedded,
                                                  localProtection: MockDomainsProtectionStore(),
                                                  internalUserDecider: MockInternalUserDecider())
        // Core and the test bundle each link Configuration. Keep the typed cohort and its cast in the same module instance.
        let flags = PrivacyConfig.MockFeatureFlagger(resolveCohortStub: TDSExperimentType.Cohort.treatment)
        let overrider = TrackerDataURLOverrider(privacyConfigurationManager: privacy, featureFlagger: flags)
        let provider = AppConfigurationURLProvider(trackerDataUrlProvider: overrider)
        let fixture = TrackerDataExperimentFixture(defaultProvider: provider)
        defer { fixture.tearDown() }
        let trackerData = PrivacyConfigTestsUtils.MockEmbeddedDataProvider(data: TrackerDataExperimentFixture.trackerData, etag: "bundled")
        let tracker = TrackerDataManager(etag: nil, data: nil, embeddedDataProvider: trackerData)
        let manager = ConfigurationManager(fetcher: fixture.fetcher,
                                           store: fixture.store,
                                           defaults: InMemoryKeyValueStore(),
                                           trackerDataManager: tracker,
                                           privacyConfigurationManager: privacy)
        defer { manager.tearDown() }

        await manager.fetchAndUpdateTrackerBlockingDependencies()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "baseline-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "baseline-tds")

        // The new privacy config must select the treatment URL in the same refresh.
        try fixture.provider.setCustomURL(fixture.experimentURL, for: .privacyConfiguration)
        await manager.fetchAndUpdateTrackerBlockingDependencies()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "experiment-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "treatment-tds")

        try fixture.provider.setCustomURL(nil, for: .privacyConfiguration)
        await manager.fetchAndUpdateTrackerBlockingDependencies()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "baseline-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "baseline-tds")
    }
}
