#if !canImport(Combine)
import Foundation

/// What StoryModel needs of Combine, which only Apple systems have: the model says that something changed, and the panel looks again.
public protocol ObservableObject: AnyObject {}
extension ObservableObject {
  /// Called on every change of a published value, before anybody has looked at it. One listener per object.
  public var onChange: (() -> Void)? {
    get { Listening.of(self) }
    set { Listening.set(self, newValue) }
  }
}
enum Listening {
  private static let lock = NSLock()
  private static var all: [ObjectIdentifier: () -> Void] = [:]
  static func of(_ o: AnyObject) -> (() -> Void)? { lock.withLock { all[ObjectIdentifier(o)] } }
  static func set(_ o: AnyObject, _ f: (() -> Void)?) { lock.withLock { all[ObjectIdentifier(o)] = f } }
}
@propertyWrapper public struct Published<Value> {
  private var value: Value
  public init(wrappedValue: Value) { value = wrappedValue }
  @available(*, unavailable, message: "Only for properties of classes") public var wrappedValue: Value { get { fatalError() } set { fatalError() } }
  public static subscript<O: ObservableObject>(_enclosingInstance o: O, wrapped _: ReferenceWritableKeyPath<O, Value>, storage storage: ReferenceWritableKeyPath<O, Published<Value>>) -> Value {
    get { o[keyPath: storage].value }
    set { o[keyPath: storage].value = newValue; Listening.of(o)?() }
  }
}
#endif
