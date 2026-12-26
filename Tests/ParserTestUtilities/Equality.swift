/// What is wrong with an `==` that is written by hand for a struct: it has to see each property.
///
/// Who adds a property to the struct finds out here that `==` needs a line for it.
///
/// - Parameters:
///   - make: Makes the value. It runs twice, because arrays that share their memory are equal without a look at the items.
///   - changed: For each property, by its name, a value that differs only there.
public func faultsOfEquality<Value: Equatable>(_ make: () -> Value, changed: [String: Value]) -> [String] {
  func properties(_ value: Value) -> [String: String] {
    Dictionary(uniqueKeysWithValues: Mirror(reflecting: value).children.map { ($0.label ?? "", String(describing: $0.value)) })
  }
  let value = make(), own = properties(value)
  var faults = value == make() ? [] : ["two equal values are different"]
  for name in Set(own.keys).union(changed.keys).sorted() {
    guard let other = changed[name] else {
      faults.append("no value differs in `\(name)`: does == see it?")
      continue
    }
    let others = properties(other), differences = own.keys.filter { own[$0] != others[$0] }
    if differences != [name] { faults.append("the value for `\(name)` differs in \(differences.sorted())") }
    if value == other || other == value { faults.append("== does not see `\(name)`") }
  }
  return faults
}

/// The same for an enum: each value has to be equal to itself, and to no other one.
///
/// - Parameter make: Makes the values, as `variants` does. It runs twice, as above.
public func faultsOfEquality<Value: Equatable>(among make: () -> [Value]) -> [String] {
  let values = make(), same = make()
  return values.indices.flatMap { first in
    same.indices.filter { (values[first] == same[$0]) != (first == $0) }.map { second in
      first == second ? "\(values[first]) is not equal to itself" : "\(values[first]) is equal to \(same[second])"
    }
  }
}

/// A case of an enum with the first one of each pair, and then for each pair the same with the second one there.
public func variants<Value, each Part>(_ make: (repeat each Part) -> Value, _ parts: repeat (each Part, each Part)) -> [Value] {
  func pick<T>(_ pair: (T, T), _ number: inout Int, _ changed: Int) -> T {
    defer { number += 1 }
    return number == changed ? pair.1 : pair.0
  }
  var count = 0
  repeat _ = pick(each parts, &count, 0)
  return (-1..<count).map { changed in
    var number = 0
    return make(repeat pick(each parts, &number, changed))
  }
}

/// Compares results on a thread with 512 KB of stack, and says what is wrong: two results of `text` have to be equal, and
/// one of `other` has to be different. The texts should differ only at the deepest level.
public func faultsOfDeepEquality<Result: Equatable & Sendable>(
  _ text: String, other: String, parse: @escaping @Sendable (String) -> Result
) -> [String] {
  onSmallStack {
    let result = parse(text)
    return (result == parse(text) ? [] : ["two results of the same text are different"])
      + (result == parse(other) ? ["the difference at the deepest level is not seen"] : [])
  }
}

/// The first depth that `isReached` is true for. It has to be true for all deeper ones too.
public func firstDepth(upTo limit: Int, where isReached: (Int) -> Bool) -> Int {
  var before = 1, found = 2
  while found < limit, !isReached(found) { (before, found) = (found, found * 2) }
  while found - before > 1 {
    let middle = (before + found) / 2
    if isReached(middle) { found = middle } else { before = middle }
  }
  return found
}
