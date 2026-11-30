import Foundation

// MARK: - Brillo general
//
// Una sola barra (0–100 %) que mueve brillo y contraste, cada uno con su propia curva:
//   valor % = mínimo + (máximo − mínimo) × p^curva      (p = barra / 100)
// Con los valores por defecto: barra 100 % → brillo 100 %, contraste 100 %;
// barra 50 % → brillo 55 %, contraste 40 %; barra 0 % → brillo 10 %, contraste 0 %.

struct GeneralCurve: Equatable {
    var min: Double, max: Double, curve: Double

    func percent(_ p: Double) -> Double {
        let x = Swift.min(1, Swift.max(0, p / 100))
        return Swift.min(100, Swift.max(0, min + (max - min) * pow(x, curve)))
    }

    /// Inverso: qué posición de la barra corresponde a un valor del control.
    func position(for percent: Double) -> Double {
        guard max != min else { return 100 }
        let x = Swift.min(1, Swift.max(0, (percent - min) / (max - min)))
        return pow(x, 1 / curve) * 100
    }
}

enum General {
    static let defaults: [String: Double] = [
        "general.bMin": 10, "general.bMax": 100, "general.bCurve": 1,
        "general.cMin": 0, "general.cMax": 100, "general.cCurve": 1.32,
    ]

    static var store: UserDefaults { CLI.defaults }

    static func value(_ key: String) -> Double { store.object(forKey: key) as? Double ?? defaults[key]! }
    static func set(_ key: String, _ v: Double) { store.set(v, forKey: key) }

    static var brightness: GeneralCurve { GeneralCurve(min: value("general.bMin"), max: value("general.bMax"), curve: value("general.bCurve")) }
    static var contrast: GeneralCurve { GeneralCurve(min: value("general.cMin"), max: value("general.cMax"), curve: value("general.cCurve")) }

    static func reset() { for k in defaults.keys { store.removeObject(forKey: k) } }

    /// Valores DDC (brillo, contraste) para una posición de la barra.
    static func raw(_ p: Double, bMax: Int, cMax: Int) -> (Int, Int) {
        (Int((brightness.percent(p) / 100 * Double(bMax)).rounded()),
         Int((contrast.percent(p) / 100 * Double(cMax)).rounded()))
    }
}
