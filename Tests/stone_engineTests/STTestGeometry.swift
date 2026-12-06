/*
STTestGeometry.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// Apple 以外では、エンジンは FoundationEssentials の上に自前の幾何の型
// （STGeometry.swift）を持つ。XCTest が読み込む Foundation にも同じ名前の
// 型があるので、テストではエンジンの型を指すよう、ここで名前を決める。
// このモジュールで宣言した名前は、読み込んだモジュールの名前より優先される

#if !canImport(Darwin)
@testable import stone_engine

typealias CGFloat = stone_engine.CGFloat
typealias CGPoint = stone_engine.CGPoint
typealias CGSize = stone_engine.CGSize
typealias CGRect = stone_engine.CGRect
#endif
