// iOS home-screen widget for Hawa (WidgetKit).
// Setup in Xcode: File > New > Target > Widget Extension, name "HawaWidget",
// replace the generated file with this one, and enable App Group
// "group.com.amrullaharab.hawa" on both Runner and HawaWidget targets.
import WidgetKit
import SwiftUI

private let appGroup = "group.com.amrullaharab.hawa"

struct HawaEntry: TimelineEntry {
    let date: Date
    let city: String
    let temp: String
    let cond: String
    let hilo: String
    let rain: String
}

struct Provider: TimelineProvider {
    func read() -> HawaEntry {
        let d = UserDefaults(suiteName: appGroup)
        return HawaEntry(
            date: Date(),
            city: d?.string(forKey: "city") ?? "Hawa",
            temp: d?.string(forKey: "temp") ?? "--°",
            cond: d?.string(forKey: "cond") ?? "",
            hilo: d?.string(forKey: "hilo") ?? "",
            rain: d?.string(forKey: "rain") ?? "")
    }
    func placeholder(in context: Context) -> HawaEntry { read() }
    func getSnapshot(in context: Context, completion: @escaping (HawaEntry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<HawaEntry>) -> Void) {
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
        completion(Timeline(entries: [read()], policy: .after(next)))
    }
}

struct HawaWidgetView: View {
    var entry: HawaEntry
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(entry.city).font(.headline)
            Text(entry.temp).font(.system(size: 40, weight: .light))
            Text(entry.cond).font(.subheadline)
            Text(entry.hilo).font(.caption)
            Text(entry.rain).font(.caption2)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.18, green: 0.5, blue: 0.93), Color(red: 0.34, green: 0.8, blue: 0.95)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

@main
struct HawaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HawaWidget", provider: Provider()) { entry in
            HawaWidgetView(entry: entry)
        }
        .configurationDisplayName("Hawa Weather")
        .description("Current weather")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
