import NoemaTests.NativeTest
/-!
Entry point of `noema-native-test` (the cases and their runner are `NoemaTests.NativeTest`).  Kept
apart so that other drivers can import the cases without a second `main`.
-/

def main (args : List String) : IO UInt32 := runMain args
