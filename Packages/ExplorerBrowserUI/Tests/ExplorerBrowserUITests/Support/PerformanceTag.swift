import Testing

extension Tag {
    /// The timing suites of the Performance test plan (AppTests/TestPlans/Performance.xctestplan
    /// selects them by this tag, because Swift Testing ignores a plan's selected tests).
    @Tag static var performance: Self
}
