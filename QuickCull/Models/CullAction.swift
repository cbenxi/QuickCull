import Foundation

struct CullAction {
    let assetIdentifier: String
    let previousDecision: CullDecision
    let newDecision: CullDecision
    let index: Int
}
