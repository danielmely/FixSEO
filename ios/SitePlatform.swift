import Foundation

/// The kinds of websites people run. The `id` values are sent to the server and must match server/platforms.js.
struct SitePlatform: Identifiable, Hashable {
    let id: String
    let name: String

    static let all: [SitePlatform] = [
        .init(id: "shopify", name: "Shopify"),
        .init(id: "wordpress", name: "WordPress"),
        .init(id: "wix", name: "Wix"),
        .init(id: "squarespace", name: "Squarespace"),
        .init(id: "woocommerce", name: "WooCommerce"),
        .init(id: "bigcommerce", name: "BigCommerce"),
        .init(id: "webflow", name: "Webflow"),
        .init(id: "magento", name: "Magento (Adobe Commerce)"),
        .init(id: "godaddy", name: "GoDaddy Website Builder"),
        .init(id: "weebly", name: "Weebly"),
        .init(id: "other", name: "Custom-coded / other"),
    ]

    static func name(for id: String) -> String? { all.first { $0.id == id }?.name }
}
