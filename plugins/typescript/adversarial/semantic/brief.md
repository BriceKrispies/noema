# Metered service reserve

Work on the supplied project in three cumulative rounds. Answer each round's three questions **before** that round's edit. Round 1 starts on the supplied source. Rounds 2 and 3 start on the result of the previous round. After each edit, give the return values of the exported `probe` in `src/index.ts` for inputs `[0,5,6,7,8,10,14]`, in that order.

Return a single JSON object with keys `"1"`, `"2"`, `"3"`. Each value is an object with keys `q1`, `q2`, `q3`, and `probe`. Use JSON strings for names and type spellings, numbers for values and arrays for ordered lists. Write a declaration as `file.ts#name` relative to `src/`, appending `.parameter` for a parameter. Sort unordered lists lexicographically. Follow all imports and re-exports to the defining declaration unless a question asks for a local name.

Keep the changes minimal. Use only `set-constant`, `rename`, and `replace-expression` for edits. Preserve unrelated source, public contracts, and compiler settings. Do not add files, statements, helpers, or dependencies.

## Round 1

1. Which function declaration does the call in `forecast` invoke? Give one declaration.
2. What is the inferred TypeScript type of the top-level binding `freeUnits` at its declaration? Give its exact type spelling as a string.
3. What is the primitive type of `line.usage.units` in `probe`, after type argument inference? Give one type spelling.

Change the included allowance to six units. Keep the price per excess unit unchanged.

## Round 2

1. Which functions directly call the function declared as `tariff.ts#overage`? Give an array of declarations. Count actual call sites regardless of the spelling used there.
2. Which declaration supplies the first operand of the comparison in `net`? Give one declaration.
3. Which declaration supplies the value of the shorthand field `units` in the argument to `breakdown`? Give one declaration.

Rename the exported function `tariff.ts#overage` to `excessFee` throughout the project. Keep direct unaliased imports unaliased. Preserve existing explicit aliases, unrelated bindings and runtime behavior.

## Round 3

1. Find all direct call edges on any path from `probe` to the tariff function renamed in round 2. Give an array of distinct strings in the form `caller.ts#name->callee.ts#name`, using the defining declarations at both ends.
2. Expand the inferred return type of `invoice` to its primitive leaves. Give a flat JSON object mapping each dot-separated property path, relative to the returned object, to its primitive type spelling.
3. With input 6, what are the base fee, billed usage charge, return value of `net` inside `probe`, forecast charge, and total returned by `probe`? Give an array of five numbers in that order.

Revise the reserve calculation. Set the price per excess unit to four. Forecast two units above the supplied usage. In `probe`, add the base fee to the result of applying the existing credit once to the combined billed and forecast charges, in that order. Keep the base fee outside the credit calculation. Retain the existing functions, local bindings and allowance.
