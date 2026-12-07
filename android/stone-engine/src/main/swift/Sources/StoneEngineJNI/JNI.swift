/*
JNI.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

import CJNI

/// The few calls of the JNI the engine needs
struct JNI {
    let env: UnsafeMutablePointer<JNIEnv?>

    private var functions: JNINativeInterface { env.pointee!.pointee }

    func string(_ jstring: jstring) -> String {
        let length = Int(functions.GetStringLength(env, jstring))
        guard let chars = functions.GetStringChars(env, jstring, nil) else { return "" }
        defer { functions.ReleaseStringChars(env, jstring, chars) }
        return String(decoding: UnsafeBufferPointer(start: chars, count: length), as: UTF16.self)
    }

    /// A Java string of the text. NewStringUTF would read modified UTF-8,
    /// which writes a character beyond the BMP as two surrogates: an emoji
    /// would come out broken
    func newString(_ string: String) -> jstring? {
        let units = Array(string.utf16)
        return units.withUnsafeBufferPointer { buffer in
            functions.NewString(env, buffer.baseAddress, jsize(buffer.count))
        }
    }

    /// The strings of a Java String[]. A null element is read as an empty
    /// string, so that what comes back stands against the array one for one
    func strings(_ array: jobjectArray) -> [String] {
        let count = Int(functions.GetArrayLength(env, array))
        var values = [String]()
        values.reserveCapacity(count)
        for index in 0 ..< count {
            guard let element = functions.GetObjectArrayElement(env, array, jsize(index)) else {
                values.append("")
                continue
            }
            values.append(string(element))
            functions.DeleteLocalRef(env, element)
        }
        return values
    }

    func ints(_ array: jintArray) -> [Int32] {
        let count = Int(functions.GetArrayLength(env, array))
        var values = [Int32](repeating: 0, count: count)
        values.withUnsafeMutableBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.GetIntArrayRegion(env, array, 0, jsize(count), base)
            }
        }
        return values
    }

    func floats(_ array: jfloatArray) -> [Float] {
        let count = Int(functions.GetArrayLength(env, array))
        var values = [Float](repeating: 0, count: count)
        values.withUnsafeMutableBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.GetFloatArrayRegion(env, array, 0, jsize(count), base)
            }
        }
        return values
    }

    func objectArray(count: Int, className: String) -> jobjectArray? {
        guard let cls = functions.FindClass(env, className) else { return nil }
        defer { functions.DeleteLocalRef(env, cls) }
        return functions.NewObjectArray(env, jsize(count), cls, nil)
    }

    func set(_ array: jobjectArray, _ index: Int, _ value: jobject?) {
        functions.SetObjectArrayElement(env, array, jsize(index), value)
        if let value { functions.DeleteLocalRef(env, value) }
    }

    func stringArray(_ strings: [String]) -> jobjectArray? {
        guard let array = objectArray(count: strings.count, className: "java/lang/String") else { return nil }
        for (index, string) in strings.enumerated() {
            set(array, index, newString(string))
        }
        return array
    }

    func intArray(_ values: [Int32]) -> jintArray? {
        guard let array = functions.NewIntArray(env, jsize(values.count)) else { return nil }
        values.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.SetIntArrayRegion(env, array, 0, jsize(values.count), base)
            }
        }
        return array
    }

    func floatArray(_ values: [Float]) -> jfloatArray? {
        guard let array = functions.NewFloatArray(env, jsize(values.count)) else { return nil }
        values.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                functions.SetFloatArrayRegion(env, array, 0, jsize(values.count), base)
            }
        }
        return array
    }
}
