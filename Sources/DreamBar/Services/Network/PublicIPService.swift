import Foundation
import Combine

final class PublicIPService: ObservableObject {

    struct IPInfo {
        var ip: String = "—"
        var location: String = "—"
        var isp: String = "—"
    }

    @Published var info = IPInfo()
    @Published var isLoading: Bool = false

    private let url = URL(string: "https://ipwho.is/")!

    init() {
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true

        var request = URLRequest(url: url)
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                defer { self.isLoading = false }

                guard error == nil,
                      let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    return
                }

                let ip       = json["ip"]           as? String ?? "—"
                let city     = json["city"]         as? String ?? ""
                let country  = json["country"]      as? String ?? ""
                let isp      = json["isp"]          as? String ?? "—"

                let location: String
                if city.isEmpty && country.isEmpty {
                    location = "—"
                } else if city.isEmpty {
                    location = country
                } else if country.isEmpty {
                    location = city
                } else {
                    location = "\(city), \(country)"
                }

                self.info = IPInfo(ip: ip, location: location, isp: isp)
            }
        }.resume()
    }
}
