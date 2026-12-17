//
//  SurveyLastSearchStateRefresherIntegrationTests.swift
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

import Testing
import Foundation
import BrowserServicesKit
import BrowserServicesKitTestsUtils
@testable import DuckDuckGo

@Suite("RMF - Survey Usage State Refresher - Integration Tests")
struct SurveyUsageStateRefresherIntegrationTests {

    @available(iOS 16, *)
    @Test("Check Refresher Correctly Uses Survey URL Builder", .timeLimit(.minutes(1)))
    func refreshUsageStatesUsesSurveyURLBuilder() throws {
        // GIVEN
        let mockProvider = MockAutofillUsageProvider(searchDauDate: Date())
        let mockFeatureDiscovery = MockFeatureDiscovery()
        mockFeatureDiscovery.setDaysSinceLastUsedValue(3, for: .aiChat)

        let sut = RemoteMessagingSurveyUsageStateRefresher(
            searchDauDateProvider: mockProvider,
            featureDiscovery: mockFeatureDiscovery
        )
        let testPath = "https://survey.example.com?last_search_state=1760054400&last_duck_ai_usage=1760054400"

        // WHEN
        let result = sut.refreshSurveyUsageStates(forURLPath: testPath)

        // THEN
        let components = try #require(URLComponents(string: result))
        #expect(components.host == "survey.example.com")
        let queryItems = try #require(components.queryItems)
        #expect(queryItems.first(where: { $0.name == "last_search_state" })?.value == "day")
        #expect(queryItems.first(where: { $0.name == "last_duck_ai_usage" })?.value == "week")
    }

}
