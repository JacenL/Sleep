import SwiftUI
import WidgetKit

@main
struct SleepControls: WidgetBundle {
    var body: some Widget {
        CaffeineControl()
        NapControl()
        RatingControl()
    }
}

struct CaffeineControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.jasonliang.sleep.caffeine") {
            ControlWidgetButton(action: OpenCaffeineForm()) {
                Label("Caffeine", systemImage: "cup.and.saucer")
            }
        }
        .displayName("Enter caffeine")
        .description("Add a drink with an optional amount and time.")
    }
}

struct NapControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.jasonliang.sleep.nap") {
            ControlWidgetButton(action: OpenNapForm()) {
                Label("Log a nap", systemImage: "powersleep")
            }
        }
        .displayName("Log a nap")
        .description("Record a nap by length or time.")
    }
}

struct RatingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.jasonliang.sleep.rating") {
            ControlWidgetButton(action: OpenRatingForm()) {
                Label("Rate alertness", systemImage: "sun.max")
            }
        }
        .displayName("Rate alertness")
        .description("Check in without reading your forecast first.")
    }
}
