extension Result {
    var failureForTest: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
