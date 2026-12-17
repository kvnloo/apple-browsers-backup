//
//  ConfigurationManagerIntegrationTests.swift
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
@testable import DuckDuckGo_Privacy_Browser
import os.log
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
        let provider = AppConfigurationURLProvider(privacyConfigurationManager: privacy,
                                                   featureFlagger: PrivacyConfig.MockFeatureFlagger(resolveCohortStub: TDSExperimentType.Cohort.treatment))
        let fixture = TrackerDataExperimentFixture(defaultProvider: provider)
        defer { fixture.tearDown() }
        let trackerData = PrivacyConfigTestsUtils.MockEmbeddedDataProvider(data: TrackerDataExperimentFixture.trackerData, etag: "bundled")
        let tracker = TrackerDataManager(etag: nil, data: nil, embeddedDataProvider: trackerData)

        // A macOS refresh also reconciles the cached HTTPS filter, even on a 304.
        fixture.store.saveData(Data(#"{"bitCount":8,"errorRate":0.01,"totalEntries":1,"sha256":"sha"}"#.utf8), for: .bloomFilterSpec)
        fixture.store.saveData(Data([0]), for: .bloomFilterBinary)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = ConfigurationManager(fetcher: fixture.fetcher,
                                           store: fixture.store,
                                           defaults: defaults,
                                           trackerDataManager: tracker,
                                           privacyConfigurationManager: privacy,
                                           contentBlockingManager: ContentBlockerRulesManagerMock(),
                                           httpsUpgrade: HTTPSUpgrade(store: FilterStore(), privacyManager: privacy, logger: .init()))
        defer { manager.tearDown() }

        await manager.refreshNow()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "baseline-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "baseline-tds")

        // The new privacy config must select the treatment URL in the same refresh.
        try fixture.provider.setCustomURL(fixture.experimentURL, for: .privacyConfiguration)
        await manager.refreshNow()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "experiment-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "treatment-tds")

        try fixture.provider.setCustomURL(nil, for: .privacyConfiguration)
        await manager.refreshNow()
        XCTAssertEqual(privacy.fetchedConfigData?.etag, "baseline-config")
        XCTAssertEqual(tracker.fetchedData?.etag, "baseline-tds")
    }
}

private struct FilterStore: HTTPSUpgradeStore {
    func loadBloomFilter() -> BloomFilter? { nil }
    func persistBloomFilter(specification: HTTPSBloomFilterSpecification, data: Data) -> Bool { false }
    func hasExcludedDomain(_ domain: String) -> Bool { false }
    func persistExcludedDomains(_ domains: [String]) -> Bool { false }
}
