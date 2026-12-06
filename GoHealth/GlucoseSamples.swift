import Foundation

/**
 The test profile's sensor: fourteen days of readings every five minutes, shaped by the example meals so each meal's
 answer follows what was on the plate. A slight rise towards morning, a dip after two training sessions, one short low
 at night and an hour without readings when the sensor was changed. In memory only; nothing reads Apple Hälsa.
 */
enum GlucoseSamples {
    static func readings(now: Date, meals: [Meal], days: Int = 14, calendar: Calendar = .current) -> [GlucoseReading] {
        let step: TimeInterval = 5 * 60
        let last = Date(timeIntervalSince1970: floor((now.timeIntervalSince1970 - 60) / step) * step)
        guard let first = calendar.date(byAdding: .day, value: -days, to: last) else { return [] }
        let today = calendar.startOfDay(for: now)

        struct Answer {
            let date: Date
            let amplitude: Double
            let peakMinutes: Double
        }
        let answers = meals.map { meal -> Answer in
            let totals = meal.totals
            let carbohydrate = totals[.carbohydrate], sugar = totals[.freeSugar]
            let fiber = totals[.fiber], fat = totals[.fat]
            let amplitude = (0.056 * carbohydrate + 0.06 * sugar)
                * (1 - 0.25 * min(1, fiber / 10)) * (1 - 0.15 * min(1, fat / 30))
            return Answer(date: meal.date, amplitude: amplitude,
                          peakMinutes: 32 + 0.4 * min(fat, 40) + min(fiber, 12))
        }

        func bump(_ x: Double, at centre: Double, width: Double) -> Double {
            exp(-pow((x - centre) / width, 2))
        }

        var readings: [GlucoseReading] = []
        var drift = 0.0
        var time = first
        while time <= last {
            let index = Int(time.timeIntervalSince1970 / step)
            let parts = calendar.dateComponents([.hour, .minute], from: time)
            let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
            let back = calendar.dateComponents([.day], from: calendar.startOfDay(for: time), to: today).day ?? 0

            // The sensor was changed ten days ago: an hour of warming up without readings.
            if back == 10 && hour >= 9 && hour < 10 {
                time = time.addingTimeInterval(step)
                continue
            }

            var value = 4.95 + 0.12 * sin(2 * .pi * (hour - 15) / 24)
                + 0.5 * bump(hour, at: 6.8, width: 1.1)
                - 0.15 * bump(hour, at: 3, width: 1.5)
                + 0.15 * sin(Double(back) * 1.7)
            for answer in answers {
                let minutes = time.timeIntervalSince(answer.date) / 60
                guard minutes >= 0, minutes <= 260 else { continue }
                let x = minutes / answer.peakMinutes
                value += answer.amplitude * x * x * exp(2 * (1 - x))
                value -= 0.12 * answer.amplitude * bump(minutes, at: 3.2 * answer.peakMinutes, width: 0.8 * answer.peakMinutes)
            }
            // Training in the late afternoon pulls the glucose down for a while.
            if back == 1 || back == 5 { value -= 0.7 * bump(hour, at: 17.6, width: 0.45) }
            // A short low one night.
            if back == 9 { value -= 1.7 * bump(hour, at: 3.2, width: 0.3) }

            // Small, smooth sensor noise that is the same on every load.
            let raw = sin(Double(index) * 12.9898) * 43758.5453
            drift = 0.85 * drift + 0.06 * ((raw - floor(raw)) * 2 - 1)
            value += drift

            readings.append(GlucoseReading(date: time, mmol: (min(22, max(2.2, value)) * 10).rounded() / 10))
            time = time.addingTimeInterval(step)
        }
        return readings
    }
}
