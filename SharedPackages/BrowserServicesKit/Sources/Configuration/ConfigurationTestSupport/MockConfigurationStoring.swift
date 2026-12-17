//
//  MockConfigurationStoring.swift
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

#if !RELEASE
import Foundation
@_spi(Testing) import Networking
import PrivacyConfig

final class MockConfigurationStoring: ConfigurationStoring {
    private let lock = NSLock()
    private var data = [Configuration: Data]()
    private var etags = [Configuration: String]()

    func loadData(for configuration: Configuration) -> Data? {
        lock.withLock { data[configuration] }
    }

    func loadEtag(for configuration: Configuration) -> String? {
        lock.withLock { etags[configuration] }
    }

    func saveData(_ data: Data, for configuration: Configuration) {
        lock.withLock { self.data[configuration] = data }
    }

    func saveEtag(_ etag: String, for configuration: Configuration) {
        lock.withLock { etags[configuration] = etag }
    }

    func loadEmbeddedEtag(for configuration: Configuration) -> String? { nil }

    func fileUrl(for configuration: Configuration) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(configuration.rawValue)
    }
}

/// Serve the two privacy configurations and their distinct tracker responses locally.
/// Both app tests use the real fetcher and reload from the same store it writes.
final class TrackerDataExperimentFixture {
    let store = MockConfigurationStoring()
    let provider: ConfigurationURLProvider
    let fetcher: ConfigurationFetcher
    static let trackerData = Data(#"{"trackers":{},"entities":{},"domains":{},"cnames":{}}"#.utf8)
    let experimentURL = URL(string: "https://example.test/experiment.json")!

    private let session: URLSession
    private let previousHandler = MockURLProtocol.requestHandler
    private let previousRequest = MockURLProtocol.lastRequest

    init(defaultProvider: ConfigurationURLProviding) {
        provider = ConfigurationURLProvider(defaultProvider: defaultProvider,
                                            internalUserDecider: MockInternalUserDecider(isInternalUser: true),
                                            store: MockCustomConfigurationURLStore())
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        self.session = session
        fetcher = ConfigurationFetcher(store: store, urlSession: session, configurationURLProvider: provider)

        let privacyURL = defaultProvider.url(for: .privacyConfiguration)
        let trackerURL = defaultProvider.url(for: .trackerDataSet)
        let treatmentURL = URL(string: TrackerDataURLOverrider.Constants.baseTDSURLString + "test/treatment.json")!
        let experiment = Data("""
        {"features":{"contentBlocking":{"state":"enabled","features":{
            "tdsNextExperimentBaseline":{"state":"enabled","settings":{"treatmentUrl":"test/treatment.json"}}
        }}}}
        """.utf8)
        let responses: [URL: (String, Data)] = [
            privacyURL: ("baseline-config", Data(#"{"features":{}}"#.utf8)),
            experimentURL: ("experiment-config", experiment),
            trackerURL: ("baseline-tds", Self.trackerData),
            treatmentURL: ("treatment-tds", Self.trackerData)
        ]
        MockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            let response = responses[url]
            let headers = ["ETag": response?.0 ?? "unchanged"]
            let http = HTTPURLResponse(url: url, statusCode: response == nil ? 304 : 200, httpVersion: nil, headerFields: headers)!
            return (http, response?.1)
        }
    }

    func tearDown() {
        session.invalidateAndCancel()
        MockURLProtocol.requestHandler = previousHandler
        MockURLProtocol.lastRequest = previousRequest
    }
}
#endif
