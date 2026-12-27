import Foundation

/// Anchor class used to locate the `MyFallCarCore` resource bundle that holds the
/// JSON data files (`parts_catalog.json`, `daily_beater.json`, `project_car.json`, `jobs.json`).
public final class MyFallCarCoreBundle: NSObject {
    /// Bundle that contains the framework resources.
    public static let bundle: Bundle = Bundle(for: MyFallCarCoreBundle.self)
}
