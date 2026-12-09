import { linter } from '@codemirror/lint';


/**
 * COMPREHENSIVE DART CLIENT-SIDE LINTER
 * 
 * Maps specific Dart Analyzer error codes to Regex/Heuristic checks.
 * Categories covered:
 * 1. Augmentation
 * 2. Constants & Patterns
 * 3. Syntax & Parsing
 * 4. Type & Null Safety
 * 5. Declaration & Naming
 * 6. Arguments & Parameters
 * 7. Control Flow
 * 8. Import/Export
 * 9. External & Native
 * 10. Directive & Annotation
 */
export const dartExtendedLinter = linter((view) => {
  const diagnostics = [];
  const doc = view.state.doc;
  const lines = doc.lines;
  const fullText = doc.toString();

  // --- 1. GLOBAL STATE TRACKING (Parsing Phase) ---
  let braceBalance = 0;  // {}
  let parenBalance = 0;  // ()
  let squareBalance = 0; // []
  let inMultiLineComment = false;
  
  // Track imports to find duplicates
  const importsSeen = new Set();
  
  // Track declaration names to find duplicates (heuristic)
  const declarationsSeen = new Set();

  // --- 2. GLOBAL STRUCTURE CHECK (Category 3: Syntax) ---
  for (let char of fullText) {
    if (char === '{') braceBalance++;
    if (char === '}') braceBalance--;
    if (char === '(') parenBalance++;
    if (char === ')') parenBalance--;
    if (char === '[') squareBalance++;
    if (char === ']') squareBalance--;
  }

  if (braceBalance !== 0) {
    diagnostics.push({
      from: doc.length - 1, to: doc.length, severity: 'error',
      message: braceBalance > 0 
        ? "mismatched_bracket: Missing closing '}'" 
        : "mismatched_bracket: Unexpected closing '}'"
    });
  }
  if (parenBalance !== 0) {
    diagnostics.push({
      from: doc.length - 1, to: doc.length, severity: 'error',
      message: "mismatched_parenthesis: Unbalanced parentheses '()'"
    });
  }

  // --- 3. LINE-BY-LINE LOGIC ENGINE ---
  for (let i = 1; i <= lines; i++) {
    const line = doc.line(i);
    const rawText = line.text;
    const trimmed = rawText.trim();

    // Skip empty lines
    if (trimmed.length === 0) continue;

    // Handle Multi-line comments
    if (trimmed.includes('/*')) inMultiLineComment = true;
    if (trimmed.includes('*/')) { inMultiLineComment = false; continue; }
    if (inMultiLineComment) continue;

// Clean Line: Remove single line comments
    const commentIndex = rawText.indexOf('//');
    let code = commentIndex !== -1 ? rawText.substring(0, commentIndex).trimRight() : rawText.trimRight();
    const cleanTrimmed = code.trim();
    if (cleanTrimmed.length === 0) continue;

    // ADDED: Remove strings ("..." and '...') to prevent rules from firing on text content
    const codeNoStrings = cleanTrimmed.replace(/(["'])(?:(?=(\\?))\2.)*?\1/g, '');

    // Calculate generic start position for errors on this line
    const startPos = line.from + rawText.indexOf(cleanTrimmed.split(' ')[0]);

    // =================================================================
    // CATEGORY 1: AUGMENTATION ERRORS
    // =================================================================
    if (cleanTrimmed.startsWith('augment class')) {
      if (cleanTrimmed.includes('extends')) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "augmentation_has_unexpected_extends_clause: Augmentations cannot use 'extends'."
        });
      }
      if (cleanTrimmed.includes('with')) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "cant_augment_class_with_extension: Augmentations cannot use 'with' (mixins)."
        });
      }
    }
    if (cleanTrimmed.match(/^augment\s+(var|int|String|double|bool|final)\s+/)) {
       diagnostics.push({
        from: startPos, to: line.to, severity: 'error',
        message: "augmentation_field_has_wrong_type: Augmentations cannot declare new fields directly."
      });
    }

    // =================================================================
    // CATEGORY 2: CONSTANT & PATTERN ERRORS
    // =================================================================
    if (cleanTrimmed.startsWith('const ')) {
      // Check for runtime values in const
      if (cleanTrimmed.match(/=\s*(new\s+|DateTime\.now|Random|File|Platform)/)) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "const_initialized_with_non_constant_value: Const variables must be compile-time constants."
        });
      }
      // Check for methods in const
      if (cleanTrimmed.match(/=\s*[a-zA-Z0-9_]+\(.*\)/) && !cleanTrimmed.includes('const ')) {
         // Heuristic: Function call without 'const' constructor inside a const definition
         diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "methods_cant_be_invoked_in_const: Invocation is not a constant expression."
        });
      }
    }
    
    if (cleanTrimmed.match(/case\s+!/)) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "unary_operator_not_supported_as_constant_pattern: Unary operators not allowed in patterns."
        });
    }

    // =================================================================
    // CATEGORY 3: SYNTAX & PARSING ERRORS
    // =================================================================
    
    // Invalid Double Literal (.5)
    if (cleanTrimmed.match(/[^\d]\.\d+/) || cleanTrimmed.startsWith('.')) {
      if (!cleanTrimmed.includes("'") && !cleanTrimmed.includes('"')) { // Ignore inside strings
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "invalid_double_literal: Double literals must have a leading zero (e.g., 0.5)."
        });
      }
    }

    // Invalid Hex Escape
    if (cleanTrimmed.match(/\\u[0-9a-fA-F]{0,3}[^0-9a-fA-F\}]/)) {
       diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "invalid_unicode_escape: Incomplete unicode escape sequence."
        });
    }

    // Missing Semicolon Logic
    const lastChar = cleanTrimmed.slice(-1);
    const validEndings = [';', '{', '}', '(', '[', ',', ':', '=>'];
    const structuralKeywords = ['if', 'else', 'for', 'while', 'class', 'enum', 'switch', 'case', 'default', 'try', 'catch', 'finally', '@', '//'];
    const isStructural = structuralKeywords.some(kw => cleanTrimmed.startsWith(kw));
    
    if (!validEndings.includes(lastChar) && !isStructural && !cleanTrimmed.endsWith('=')) {
       // Check next line to see if it's a method chain (.)
       const nextLineIndex = i; // i is 1-based, array is 0-based, so next line is at index i
       const nextLine = lines > i ? doc.line(i + 1).text.trim() : "";
       
       if (!nextLine.startsWith('.')) {
          diagnostics.push({
            from: line.to, to: line.to, severity: 'error',
            message: "missing_semicolon: Expected a semicolon."
          });
       }
    }

    // =================================================================
    // CATEGORY 4: TYPE & NULL SAFETY ERRORS
    // =================================================================
    
    // invalid_assignment_type
    if (cleanTrimmed.match(/\bint\s+[a-zA-Z0-9_]+\s*=\s*["']/)) {
       diagnostics.push({
        from: startPos, to: line.to, severity: 'error',
        message: "invalid_assignment_type: A value of type 'String' can't be assigned to a variable of type 'int'."
      });
    }
    
    // nullable_type_in_catch_clause
    if (cleanTrimmed.includes('catch') && cleanTrimmed.includes('null')) {
       diagnostics.push({
        from: startPos, to: line.to, severity: 'error',
        message: "nullable_type_in_catch_clause: Catch clauses cannot capture 'null'."
      });
    }

    // invalid_null_aware_operator
    if (cleanTrimmed.match(/\?\.\s*\(/)) {
       // ?. used on a method call directly might be valid, but checking basic syntax errors
    }

    // =================================================================
    // CATEGORY 5: DECLARATION & NAMING ERRORS
    // =================================================================
    
    // Class names (PascalCase)
    const classMatch = cleanTrimmed.match(/^\s*(class|enum|mixin|extension)\s+([a-z][a-zA-Z0-9_]*)/);
    if (classMatch) {
      diagnostics.push({
        from: startPos + classMatch[0].indexOf(classMatch[2]),
        to: startPos + classMatch[0].length,
        severity: 'warning',
        message: "camel_case_types: Type names should start with an Uppercase letter."
      });
    }

    // Variable names (camelCase)
    const varMatch = cleanTrimmed.match(/^\s*(var|int|double|bool|String|final|const)\s+([A-Z][a-zA-Z0-9_]*)\s*=/);
    if (varMatch) {
        // Exclude constants usually in SNAKE_CASE or UPPER
        if(varMatch[2] !== varMatch[2].toUpperCase()) {
            diagnostics.push({
                from: startPos + varMatch[0].indexOf(varMatch[2]),
                to: startPos + varMatch[0].length,
                severity: 'warning',
                message: "non_constant_identifier_names: Variable names should start with a lowercase letter."
            });
        }
    }

    // constructors_cant_have_return_type
    if (cleanTrimmed.match(/void\s+[A-Z]\w+\s*\(/)) {
       diagnostics.push({
        from: startPos, to: line.to, severity: 'error',
        message: "constructors_cant_have_return_type: Constructors cannot have a return type."
      });
    }

// DELETED: Duplicate definition check - This was causing false positives across function scopes
// Without proper scope tracking, this check is unsafe and should be removed
// The original code (lines 242-253) has been commented out:
/*
const defMatch = cleanTrimmed.match(/^(class|void|int|String|double|bool)\s+([a-zA-Z0-9_]+)/);
if (defMatch) {
    const name = defMatch[2];
    if (declarationsSeen.has(name)) {
         diagnostics.push({
            from: startPos, to: line.to, severity: 'error',
            message: `duplicate_definition: The name '${name}' is already defined.`
        });
    } else {
        declarationsSeen.add(name);
    }
}
*/

    // =================================================================
    // CATEGORY 6: ARGUMENT & PARAMETER ERRORS
    // =================================================================
    
    // missing_default_value_for_parameter (Heuristic for named optional without default)
    // e.g. ({int x}) -> Error if not required or nullable
    if (cleanTrimmed.match(/\{int\s+[a-zA-Z]+\}/)) {
        diagnostics.push({
            from: startPos, to: line.to, severity: 'error',
            message: "missing_default_value_for_parameter: The parameter can't have a value of 'null' because of its type, but the implicit default value is 'null'."
        });
    }

    // wrong_number_of_type_arguments (List<int, String>)
    if (cleanTrimmed.match(/List\s*<\s*\w+\s*,\s*\w+\s*>/)) {
       diagnostics.push({
        from: startPos, to: line.to, severity: 'error',
        message: "wrong_number_of_type_arguments: List expects 1 type argument."
      });
    }

    // =================================================================
    // CATEGORY 7: CONTROL FLOW & DEAD CODE
    // =================================================================
    
    // dead_code (after return)
    // We check the PREVIOUS line for a return/throw
    if (i > 1) {
        const prevLine = doc.line(i - 1).text.trim();
        if ((prevLine.startsWith('return') || prevLine.startsWith('throw')) && 
            !prevLine.includes('if') && // exclude single line ifs
            !cleanTrimmed.startsWith('}') && // closing brace is fine
            !cleanTrimmed.startsWith('case') && 
            !cleanTrimmed.startsWith('default')) {
            diagnostics.push({
                from: startPos, to: line.to, severity: 'warning',
                message: "dead_code: Dead code detected after return/throw."
            });
        }
    }

    // missing_enum_constant_in_switch (Empty switch)
    if (cleanTrimmed.startsWith('switch') && cleanTrimmed.includes('{}')) {
        diagnostics.push({
            from: startPos, to: line.to, severity: 'warning',
            message: "missing_enum_constant_in_switch: Switch block is empty."
        });
    }

    // =================================================================
    // CATEGORY 8: IMPORT/EXPORT ERRORS
    // =================================================================
    // =================================================================
    // CATEGORY 8: IMPORT/EXPORT ERRORS (UPDATED)
    // =================================================================
    // We use matchAll with /g flag to find MULTIPLE imports on the same line
    const importMatches = cleanTrimmed.matchAll(/import\s+['"]([^'"]+)['"]/g);
    
    for (const match of importMatches) {
        const path = match[1]; // The part inside the quotes
        
        if (path) {
            if (importsSeen.has(path)) {
                // Found a duplicate!
                diagnostics.push({
                    // Calculate exact position of the duplicate
                    from: startPos + match.index, 
                    to: startPos + match.index + match[0].length, 
                    severity: 'warning',
                    message: "duplicate_import: This library is already imported."
                });
            }
            importsSeen.add(path);

            if (path === 'dart:io') {
                diagnostics.push({
                    from: startPos + match.index,
                    to: startPos + match.index + match[0].length,
                    severity: 'error',
                    message: "invalid_use_of_internal_library: 'dart:io' is not supported in this environment."
                });
            }
        }
    }
   
    // =================================================================
    // CATEGORY 9: EXTERNAL & NATIVE ERRORS
    // =================================================================
    // external_or_native_method_cant_have_body
    if (cleanTrimmed.startsWith('external ') && cleanTrimmed.includes('{')) {
        diagnostics.push({
            from: startPos, to: line.to, severity: 'error',
            message: "external_or_native_method_cant_have_body: External members cannot have a body."
        });
    }

    // =================================================================
    // CATEGORY 10: DIRECTIVE & ANNOTATION ERRORS
    // =================================================================
    
    // invalid_override_of_non_virtual_member
    if (cleanTrimmed.startsWith('@override')) {
        // Look ahead for static (simplified check on same or next line)
        if (rawText.includes('static')) {
             diagnostics.push({
                from: startPos, to: line.to, severity: 'error',
                message: "invalid_override_of_non_virtual_member: Static members cannot be overridden."
            });
        }
    }
    
    // directive_missing_required_argument
    if (cleanTrimmed.startsWith('part of') && !cleanTrimmed.includes("'") && !cleanTrimmed.includes('"')) {
         diagnostics.push({
            from: startPos, to: line.to, severity: 'error',
            message: "directive_missing_required_argument: Expected a string literal."
        });
    }
  }

  // --- 1. GLOBAL CONTEXT & STATE TRACKING ---
  braceBalance = 0;
  inMultiLineComment = false;
  
  // State Sets
  const importedLibraries = new Set();
  const definedIdentifiers = new Set();
  
  // Context Flags
  let currentClass = null;
  let isWidgetClass = false;
  let isImmutableClass = false;
  let insideMethod = false;
  let insideSwitch = false;
  let insideTry = false;
  let insideFinally = false;
  let insideAsyncFunction = false;
  let insideSetter = false;
  let insideGetter = false;
  let insideEnum = false;
  let insideExtension = false;
  
  // For tracking overrides
  const overriddenMethods = new Map();
  
  // For tracking equals/hashCode
  let hasEqualsOperator = false;
  let hasHashCodeGetter = false;

  // --- 2. GLOBAL TEXT CHECKS ---
  
  // [eol_at_end_of_file]
  if (fullText.length > 0 && !fullText.endsWith('\n')) {
     diagnostics.push({
        from: doc.length - 1, to: doc.length, severity: 'info',
        message: "eol_at_end_of_file: Files should end with a newline.",
        rule: 'eol_at_end_of_file'
     });
  }

  // Check for null safety enablement
  const hasNullSafety = fullText.includes('// @dart=2.12') || 
                        fullText.includes('// @dart=2.13') ||
                        fullText.includes('// @dart=2.14') ||
                        fullText.includes('// @dart=2.15') ||
                        fullText.includes('// @dart=2.16') ||
                        fullText.includes('// @dart=2.17') ||
                        fullText.includes('// @dart=2.18') ||
                        fullText.includes('// @dart=2.19') ||
                        fullText.includes('// @dart=3');
  
  if (!hasNullSafety) {
    diagnostics.push({
      from: 0, to: Math.min(100, doc.length), severity: 'warning',
      message: "enable_null_safety: Consider enabling sound null safety.",
      rule: 'enable_null_safety'
    });
  }

  // --- 3. LINE-BY-LINE ANALYSIS ---
  for (let i = 1; i <= lines; i++) {
    const line = doc.line(i);
    const rawText = line.text;
    const trimmed = rawText.trim();
    const startPos = line.from + rawText.indexOf(trimmed.split(' ')[0]);

    // A. PRE-PROCESSING
    if (trimmed.length === 0) continue;

    // Multi-line comment handling
    if (trimmed.includes('/*')) inMultiLineComment = true;
    if (trimmed.includes('*/')) { inMultiLineComment = false; continue; }
    if (inMultiLineComment) continue;

    // Single line comment handling
    const commentIndex = rawText.indexOf('//');
    const isCommentOnly = commentIndex !== -1 && rawText.substring(0, commentIndex).trim().length === 0;

    // [slash_for_doc_comments]
    if (trimmed.startsWith('/**')) {
       diagnostics.push({ 
         from: startPos, to: line.to, severity: 'info', 
         message: "slash_for_doc_comments: Prefer using /// for doc comments.",
         rule: 'slash_for_doc_comments'
       });
    }
    
    // [flutter_style_todos]
    if (rawText.includes('//') && rawText.includes('TODO')) {
      const todoMatch = rawText.match(/\/\/\s*TODO/);
      if (todoMatch && !rawText.match(/\/\/\s*TODO\([a-zA-Z0-9_-]+\):/)) {
        diagnostics.push({ 
          from: line.from + todoMatch.index, to: line.to, severity: 'info', 
          message: "flutter_style_todos: Use format: // TODO(username): message, https://URL-to-issue",
          rule: 'flutter_style_todos'
        });
      }
    }

    if (isCommentOnly) continue;

// Strip comments for code analysis
    let code = commentIndex !== -1 ? rawText.substring(0, commentIndex).trimEnd() : rawText.trimEnd();
    const cleanTrimmed = code.trim();
    if (cleanTrimmed.length === 0) continue;

    // ADDED: Remove strings ("..." and '...') to prevent rules from firing on text content
    const codeNoStrings = cleanTrimmed.replace(/(["'])(?:(?=(\\?))\2.)*?\1/g, '');

    // B. CONTEXT UPDATE (Heuristic State Machine)
    
    // Class detection
    if (cleanTrimmed.match(/^class\s+/)) {
        const match = cleanTrimmed.match(/class\s+(\w+)/);
        if (match) currentClass = match[1];
        isWidgetClass = cleanTrimmed.includes('StatelessWidget') || 
                       cleanTrimmed.includes('StatefulWidget') ||
                       cleanTrimmed.includes('Widget');
        isImmutableClass = cleanTrimmed.includes('@immutable');
        insideEnum = false;
        insideExtension = false;
        
        // [avoid_classes_with_only_static_members] - track for later
        if (i < lines) {
          let nextLine = i + 1;
          let hasNonStatic = false;
          while (nextLine <= Math.min(i + 20, lines)) {
            const nextText = doc.line(nextLine).text.trim();
            if (nextText.includes('{')) break;
            if (nextText.includes('static')) {
              // Keep checking
            } else if (nextText.match(/^\w+\s+\w+\(/)) {
              hasNonStatic = true;
              break;
            }
            nextLine++;
          }
          // This check would be completed after full class parsing
        }
    }
    
    // Enum detection
    if (cleanTrimmed.match(/^enum\s+/)) {
      insideEnum = true;
      currentClass = null;
      isWidgetClass = false;
    }
    
    // Extension detection
    if (cleanTrimmed.match(/^extension\s+/)) {
      insideExtension = true;
      currentClass = null;
      isWidgetClass = false;
    }
    
    // Method/function detection
    if (cleanTrimmed.match(/^\w+\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\(/)) {
      insideMethod = true;
      insideSetter = cleanTrimmed.startsWith('set ');
      insideGetter = cleanTrimmed.startsWith('get ');
      insideAsyncFunction = cleanTrimmed.includes(' async') || 
                           cleanTrimmed.includes('Future<');
    }
    
    // Override detection
    if (cleanTrimmed.includes('@override')) {
      // Look for method name in next few lines
      for (let j = i + 1; j <= Math.min(i + 5, lines); j++) {
        const nextLine = doc.line(j).text.trim();
        const methodMatch = nextLine.match(/(\w+)\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\(/);
        if (methodMatch) {
          overriddenMethods.set(methodMatch[1], {
            line: i,
            hasAnnotation: true
          });
          break;
        }
      }
    }
    
    // Hash code detection
    if (cleanTrimmed.includes('int get hashCode')) {
      hasHashCodeGetter = true;
    }
    
    // Equals operator detection
    if (cleanTrimmed.includes('bool operator ==')) {
      hasEqualsOperator = true;
    }
    
    // Control flow context
    if (cleanTrimmed.startsWith('try ')) insideTry = true;
    if (cleanTrimmed.startsWith('finally')) insideFinally = true;
    if (cleanTrimmed.startsWith('switch ')) insideSwitch = true;
    if (cleanTrimmed.startsWith('}') && insideSwitch) insideSwitch = false;
    
    // Braces
    const openBraces = (cleanTrimmed.match(/\{/g) || []).length;
    const closeBraces = (cleanTrimmed.match(/\}/g) || []).length;
    braceBalance += openBraces - closeBraces;
    
    if (braceBalance === 0) {
        currentClass = null; 
        isWidgetClass = false; 
        insideMethod = false; 
        insideFinally = false;
        insideTry = false;
        insideEnum = false;
        insideExtension = false;
        insideSetter = false;
        insideGetter = false;
        insideAsyncFunction = false;
        
        // Reset equals/hashCode tracking at class end
        if (hasEqualsOperator && !hasHashCodeGetter) {
          // This check should be done at class level, not line level
        }
        hasEqualsOperator = false;
        hasHashCodeGetter = false;
    }

    // =================================================================
    // C. ERROR PRONE & SYNTAX RULES
    // =================================================================

    // [valid_regexps]
    if (cleanTrimmed.includes("RegExp(r'")) {
        const match = cleanTrimmed.match(/RegExp\(r'([^']+)'\)/);
        if (match) {
            try { new RegExp(match[1]); } catch(e) {
                diagnostics.push({ 
                  from: startPos, to: line.to, severity: 'error', 
                  message: "valid_regexps: Invalid Regular Expression syntax.",
                  rule: 'valid_regexps'
                });
            }
        }
    }

// [throw_in_finally]
    if (insideFinally && codeNoStrings.includes('throw ')) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'error',
          message: "throw_in_finally: Avoid throwing exceptions in finally blocks.",
          rule: 'throw_in_finally'
        });
    }

// [control_flow_in_finally]
    if (insideFinally && (codeNoStrings.match(/\breturn\b/) || codeNoStrings.match(/\bbreak\b/) || codeNoStrings.match(/\bcontinue\b/))) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'warning',
          message: "control_flow_in_finally: Avoid control flow in finally blocks.",
          rule: 'control_flow_in_finally'
        });
    }

    // [avoid_empty_else]
    if (cleanTrimmed.match(/else\s*\{\s*\}/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "avoid_empty_else: Avoid empty else statements.",
          rule: 'avoid_empty_else'
        });
    }

    // [empty_statements]
    if (cleanTrimmed === ';') {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "empty_statements: Avoid empty statements (stray semicolons).",
          rule: 'empty_statements'
        });
    }

    // [empty_constructor_bodies]
    if (cleanTrimmed.match(/\)\s*\{\s*\}/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "empty_constructor_bodies: Use ; instead of {} for empty constructor bodies.",
          rule: 'empty_constructor_bodies'
        });
    }

    // [no_duplicate_case_values] (Heuristic: checks previous line only)
    if (insideSwitch && cleanTrimmed.startsWith('case ')) {
      const caseValue = cleanTrimmed.substring(4).trim();
      // Check previous 10 lines for same case
      for (let j = Math.max(1, i - 10); j < i; j++) {
        const prevLine = doc.line(j).text.trim();
        if (prevLine.startsWith('case ') && prevLine.substring(4).trim() === caseValue) {
          diagnostics.push({ 
            from: startPos, to: line.to, severity: 'warning', 
            message: "no_duplicate_case_values: Duplicate case value found.",
            rule: 'no_duplicate_case_values'
          });
          break;
        }
      }
    }

    // [no_default_cases] - warn if default case in enum switch
    if (insideSwitch && cleanTrimmed.includes('default:')) {
      // This would need enum context detection
    }

    // [unrelated_type_equality_checks]
    if (cleanTrimmed.match(/\b\d+\s*==\s*['"]/) || cleanTrimmed.match(/['"]\s*==\s*\d+/)) {
         diagnostics.push({ 
           from: startPos, to: line.to, severity: 'warning', 
           message: "unrelated_type_equality_checks: Comparing unrelated types.",
           rule: 'unrelated_type_equality_checks'
         });
    }

    // [avoid_returning_null_for_void]
    if (cleanTrimmed.match(/return\s+null\s*;/) && insideMethod && !insideAsyncFunction) {
        // Check if method returns void (simplified check)
        for (let j = i; j >= Math.max(1, i - 10); j--) {
          const prevLine = doc.line(j).text.trim();
          if (prevLine.match(/^void\s+\w+\(/)) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'error', 
              message: "avoid_returning_null_for_void: Do not return null from void functions.",
              rule: 'avoid_returning_null_for_void'
            });
            break;
          }
        }
    }

    // [literal_only_boolean_expressions]
    if (cleanTrimmed.match(/if\s*\(\s*(true|false)\s*\)/) || 
        cleanTrimmed.match(/while\s*\(\s*(true|false)\s*\)/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "literal_only_boolean_expressions: Condition is always true or false.",
          rule: 'literal_only_boolean_expressions'
        });
    }

    // [no_adjacent_strings_in_list]
    if (cleanTrimmed.match(/\[[^\]]*['"]\s+['"][^\]]*\]/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "no_adjacent_strings_in_list: Adjacent strings in a list (missing comma?).",
          rule: 'no_adjacent_strings_in_list'
        });
    }

    // [test_types_in_equals]
    if (cleanTrimmed.includes('bool operator ==') && !cleanTrimmed.includes('other is')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "test_types_in_equals: operator == should test type of argument with 'is'.",
          rule: 'test_types_in_equals'
        });
    }

    // [avoid_void_async]
    if (cleanTrimmed.match(/void\s+\w+\(.*\)\s+async/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'error', 
          message: "avoid_void_async: Async functions should return Future<void>.",
          rule: 'avoid_void_async'
        });
    }

    // [await_only_futures]
    if (cleanTrimmed.match(/\bawait\s+['"\d]/) || cleanTrimmed.match(/\bawait\s+(true|false)/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "await_only_futures: Do not await literals.",
          rule: 'await_only_futures'
        });
    }

    // [unawaited_futures]
    if (insideAsyncFunction && cleanTrimmed.match(/^\w+\(/) && 
        !cleanTrimmed.includes('await') && 
        !cleanTrimmed.includes('return') &&
        !cleanTrimmed.includes('=') &&
        cleanTrimmed.endsWith(';')) {
      // Simple heuristic for unawaited futures in async functions
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'warning', 
        message: "unawaited_futures: Unawaited future in async function.",
        rule: 'unawaited_futures'
      });
    }

    // [no_logic_in_create_state]
    if (isWidgetClass && cleanTrimmed.includes('createState()') && 
        !cleanTrimmed.match(/=>\s*[A-Z]/) && !cleanTrimmed.match(/return\s+[A-Z]/)) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'warning', 
        message: "no_logic_in_create_state: createState() should only return a State instance.",
        rule: 'no_logic_in_create_state'
      });
    }

    // [no_self_assignments]
    if (cleanTrimmed.match(/(\w+)\s*=\s*\1\s*;/)) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'warning', 
        message: "no_self_assignments: Variable assigned to itself.",
        rule: 'no_self_assignments'
      });
    }

    // [no_runtimetype_tostring]
    if (cleanTrimmed.includes('.runtimeType.toString()')) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'warning', 
        message: "no_runtimetype_tostring: Avoid calling toString() on runtimeType.",
        rule: 'no_runtimetype_tostring'
      });
    }

    // =================================================================
    // D. STYLE RULES (Effective Dart)
    // =================================================================

    // [lines_longer_than_80_chars]
    if (line.length > 80 && !code.includes('http') && !code.includes('//')) {
        diagnostics.push({ 
          from: line.from + 80, to: line.to, severity: 'info', 
          message: "lines_longer_than_80_chars: Avoid lines > 80 chars.",
          rule: 'lines_longer_than_80_chars'
        });
    }

    // [camel_case_types]
    const typeDef = cleanTrimmed.match(/^(class|enum|mixin|extension|typedef)\s+([a-zA-Z0-9_]+)/);
    if (typeDef && /^[a-z]/.test(typeDef[2])) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: `camel_case_types: '${typeDef[2]}' should be UpperCamelCase.`,
          rule: 'camel_case_types'
        });
    }

    // [camel_case_extensions]
    if (cleanTrimmed.startsWith('extension') && !cleanTrimmed.startsWith('extension on')) {
      const extMatch = cleanTrimmed.match(/extension\s+([a-zA-Z0-9_]+)/);
      if (extMatch && /^[a-z]/.test(extMatch[1])) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "camel_case_extensions: Extensions should be UpperCamelCase.",
          rule: 'camel_case_extensions'
        });
      }
    }

    // [library_names]
    if (cleanTrimmed.startsWith('library') && cleanTrimmed.match(/library\s+[A-Z]/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "library_names: Library names should be lowercase_with_underscores.",
          rule: 'library_names'
        });
    }

    // [non_constant_identifier_names]
    const varDeclMatch = cleanTrimmed.match(/^(var|final|const|int|bool|double|String)\s+([A-Z][a-zA-Z0-9_]*)\s*[=;]/);
    if (varDeclMatch) {
        const varName = varDeclMatch[2];
        // Exception: underscores allowed for private, ALL_CAPS for constants
        if (!varName.startsWith('_') && varName !== varName.toUpperCase()) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'info', 
              message: "non_constant_identifier_names: Variable names should be lowerCamelCase.",
              rule: 'non_constant_identifier_names'
            });
        }
    }

    // [constant_identifier_names]
    if (cleanTrimmed.match(/const\s+[a-z][a-zA-Z0-9_]*\s*=/)) {
      const constMatch = cleanTrimmed.match(/const\s+([a-zA-Z0-9_]+)/);
      if (constMatch && /^[a-z]/.test(constMatch[1])) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "constant_identifier_names: Public constants should be UpperCamelCase.",
          rule: 'constant_identifier_names'
        });
      }
    }

    // [curly_braces_in_flow_control_structures]
    if ((cleanTrimmed.startsWith('if') || cleanTrimmed.startsWith('for') || cleanTrimmed.startsWith('while')) 
        && !code.includes('{') && !code.includes('=>') && !cleanTrimmed.endsWith(';')) {
         diagnostics.push({ 
           from: startPos, to: line.to, severity: 'info', 
           message: "curly_braces_in_flow_control_structures: Use curly braces for flow control.",
           rule: 'curly_braces_in_flow_control_structures'
         });
    }

    // [always_put_control_body_on_new_line]
    if (cleanTrimmed.match(/(if|for|while)\s*\(.*\)\s*\{?\s*\S/) && !cleanTrimmed.includes('=>')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "always_put_control_body_on_new_line: Put control structure body on new line.",
          rule: 'always_put_control_body_on_new_line'
        });
    }

    // [prefer_single_quotes]
    if (code.includes('"') && !code.includes("'") && !code.includes('${') && !code.includes("\\")) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_single_quotes: Use single quotes where possible.",
          rule: 'prefer_single_quotes'
        });
    }

    // [prefer_adjacent_string_concatenation]
    if (code.match(/'\s*\+\s*'/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_adjacent_string_concatenation: Use adjacent strings instead of +.",
          rule: 'prefer_adjacent_string_concatenation'
        });
    }

    // [prefer_interpolation_to_compose_strings]
    if (code.match(/'\s*\+\s*\w+\s*\+/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_interpolation_to_compose_strings: Use interpolation (\${variable}) instead of concatenation.",
          rule: 'prefer_interpolation_to_compose_strings'
        });
    }

    // [unnecessary_brace_in_string_interps]
    if (code.match(/\$\{[a-zA-Z0-9_]+\}/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "unnecessary_brace_in_string_interps: Remove braces for simple identifiers: \$variable instead of \${variable}.",
          rule: 'unnecessary_brace_in_string_interps'
        });
    }

    // [avoid_print]
    if (code.match(/\bprint\s*\(/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "avoid_print: Don't use print() in production code.",
          rule: 'avoid_print'
        });
    }

    // [prefer_is_empty]
    if (code.match(/\.length\s*==\s*0/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_is_empty: Use .isEmpty instead of .length == 0.",
          rule: 'prefer_is_empty'
        });
    }
    
    // [prefer_is_not_empty]
    if (code.match(/\.length\s*>\s*0/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_is_not_empty: Use .isNotEmpty instead of .length > 0.",
          rule: 'prefer_is_not_empty'
        });
    }

    // [prefer_is_not_operator]
    if (code.match(/!\s*\(.*\s+is\s+\)/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_is_not_operator: Use is! instead of !(x is Type).",
          rule: 'prefer_is_not_operator'
        });
    }

    // [unnecessary_new]
    if (code.match(/\bnew\s+[A-Z]/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "unnecessary_new: Keyword 'new' is unnecessary in Dart 2.",
          rule: 'unnecessary_new'
        });
    }

    // [unnecessary_const]
    if (code.match(/const\s+.*const\s+/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "unnecessary_const: Nested const is unnecessary.",
          rule: 'unnecessary_const'
        });
    }

    // [unnecessary_this]
    if (code.match(/\bthis\.([a-zA-Z0-9_]+)\b/) && !insideSetter) {
        const memberName = code.match(/\bthis\.([a-zA-Z0-9_]+)\b/)[1];
        // Check if there's a parameter with same name
        const hasShadowing = cleanTrimmed.match(new RegExp(`\\b${memberName}\\s*[=),]`));
        if (!hasShadowing) {
          diagnostics.push({ 
            from: startPos, to: line.to, severity: 'info', 
            message: "unnecessary_this: Only use 'this.' if shadowing a variable.",
            rule: 'unnecessary_this'
          });
        }
    }

    // [prefer_conditional_assignment]
    if (code.match(/if\s*\(\s*(\w+)\s*==\s*null\s*\)\s*\1\s*=/)) {
         diagnostics.push({ 
           from: startPos, to: line.to, severity: 'info', 
           message: "prefer_conditional_assignment: Use ??= instead of if-null check.",
           rule: 'prefer_conditional_assignment'
         });
    }

    // [prefer_if_null_operators]
    if (code.match(/\w+\s*!=\s*null\s*\?\s*/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_if_null_operators: Use ?? operator for null checks.",
          rule: 'prefer_if_null_operators'
        });
    }

    // [unnecessary_null_in_if_null_operators]
    if (code.includes('?? null')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "unnecessary_null_in_if_null_operators: Remove '?? null' (it's always null).",
          rule: 'unnecessary_null_in_if_null_operators'
        });
    }

    // [unnecessary_await_in_return]
    if (code.match(/return\s+await\s+/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "unnecessary_await_in_return: return await is usually unnecessary.",
          rule: 'unnecessary_await_in_return'
        });
    }

    // [join_return_with_assignment]
    if (cleanTrimmed.match(/^([a-zA-Z0-9_]+)\s*=\s*.*;/) && i < lines) {
        const varName = cleanTrimmed.split('=')[0].trim();
        const nextLine = doc.line(i + 1).text.trim();
        if (nextLine === `return ${varName};`) {
             diagnostics.push({ 
               from: startPos, to: line.to, severity: 'info', 
               message: "join_return_with_assignment: Join assignment and return: return value = expression;",
               rule: 'join_return_with_assignment'
             });
        }
    }

    // [prefer_final_locals]
    if (cleanTrimmed.match(/var\s+(\w+)\s*=/)) {
      const varName = cleanTrimmed.match(/var\s+(\w+)\s*=/)[1];
      // Check if variable is reassigned later (simplified)
      let isReassigned = false;
      for (let j = i + 1; j <= Math.min(i + 50, lines); j++) {
        const laterLine = doc.line(j).text.trim();
        if (laterLine.match(new RegExp(`${varName}\\s*=`)) && 
            !laterLine.match(new RegExp(`${varName}\\s*==`))) {
          isReassigned = true;
          break;
        }
        if (laterLine.includes('}')) break; // Exit scope
      }
      if (!isReassigned) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_final_locals: Local variable could be final.",
          rule: 'prefer_final_locals'
        });
      }
    }

    // [prefer_final_fields]
    if (currentClass && cleanTrimmed.match(/^\s*(var|late\s+var)\s+_[a-z]/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_final_fields: Private fields should be final if possible.",
          rule: 'prefer_final_fields'
        });
    }

    // [use_late_for_private_fields_and_variables]
    if (currentClass && cleanTrimmed.match(/^\s*final\s+_[a-z]/) && 
        cleanTrimmed.includes(';') && !cleanTrimmed.includes('=')) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "use_late_for_private_fields_and_variables: Consider using late for private non-nullable fields.",
        rule: 'use_late_for_private_fields_and_variables'
      });
    }

    // =================================================================
    // E. FLUTTER-SPECIFIC RULES
    // =================================================================

    // [avoid_unnecessary_containers]
    if (code.match(/Container\([^)]*\)/) && !code.includes('child:') && !code.includes('color:')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "avoid_unnecessary_containers: Use SizedBox or nothing instead of empty Container.",
          rule: 'avoid_unnecessary_containers'
        });
    }

    // [sized_box_for_whitespace]
    if (code.match(/Container\([^)]*(width|height):\s*\d+/)) {
        if (!code.includes('decoration:') && !code.includes('color:')) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'info', 
              message: "sized_box_for_whitespace: Use SizedBox for simple sizing.",
              rule: 'sized_box_for_whitespace'
            });
        }
    }

    // [sized_box_shrink_expand]
    if (code.match(/SizedBox\([^)]*(width|height):\s*(double\.infinity|0)/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "sized_box_shrink_expand: Use SizedBox.expand() or SizedBox.shrink().",
          rule: 'sized_box_shrink_expand'
        });
    }

    // [use_colored_box]
    if (code.match(/Container\([^)]*color:/) && !code.includes('decoration:')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "use_colored_box: Use ColoredBox for containers with only color.",
          rule: 'use_colored_box'
        });
    }

    // [use_decorated_box]
    if (code.match(/Container\([^)]*decoration:/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "use_decorated_box: Use DecoratedBox for containers with only decoration.",
          rule: 'use_decorated_box'
        });
    }

    // [use_build_context_synchronously]
    if (code.includes('await') && (code.includes('Navigator.') || code.includes('context.'))) {
        if (code.indexOf('await') < Math.max(code.indexOf('Navigator'), code.indexOf('context'))) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'warning', 
              message: "use_build_context_synchronously: Check mounted before using BuildContext after async gap.",
              rule: 'use_build_context_synchronously'
            });
        }
    }

    // [use_key_in_widget_constructors]
    if (currentClass && isWidgetClass && cleanTrimmed.includes(currentClass + '(')) {
      const constructorMatch = cleanTrimmed.match(new RegExp(`${currentClass}\\s*\\(([^)]*)`));
      if (constructorMatch) {
        const params = constructorMatch[1];
        if (!params.includes('Key') && !params.includes('super.key') && !params.includes('super(')) {
          diagnostics.push({ 
            from: startPos, to: line.to, severity: 'info', 
            message: "use_key_in_widget_constructors: Widgets should have a Key parameter.",
            rule: 'use_key_in_widget_constructors'
          });
        }
      }
    }

    // [use_full_hex_values_for_flutter_colors]
    if (code.match(/Color\s*\(\s*0x[0-9A-Fa-f]{6}\s*\)/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "use_full_hex_values_for_flutter_colors: Use 8-digit hex values (include alpha): 0xFFRRGGBB.",
          rule: 'use_full_hex_values_for_flutter_colors'
        });
    }

    // [sort_child_properties_last] - Added Flutter rule
    if (cleanTrimmed.match(/child:\s*[^,]+,\s*[a-z]+:/)) {
        diagnostics.push({
          from: startPos, to: line.to, severity: 'warning',
          message: "sort_child_properties_last: The 'child' property should be the last argument.",
          rule: 'sort_child_properties_last'
        });
    }

    // [prefer_const_constructors] - Added Flutter rule for performance
    if (cleanTrimmed.match(/=\s*(Container|SizedBox|Padding|Center|Row|Column|Text|Icon)\(/) &&
        !cleanTrimmed.includes('const ') &&
        !cleanTrimmed.includes('new ')) {
        
        // Heuristic: If it has no variables (no $), it might need const
        if (!cleanTrimmed.includes('$') && !cleanTrimmed.match(/[a-z][a-zA-Z0-9_]*\(/)) {
             diagnostics.push({
              from: startPos, to: line.to, severity: 'info',
              message: "prefer_const_constructors: Add 'const' modifier for better performance.",
              rule: 'prefer_const_constructors'
            });
        }
    }

    // =================================================================
    // F. DECLARATIONS & TYPES
    // =================================================================

    // [always_declare_return_types]
    if (cleanTrimmed.match(/^[a-z][a-zA-Z0-9_]*\s*\(.*\)\s*[\{=>]/)) {
        if (!cleanTrimmed.startsWith('set ') && !cleanTrimmed.startsWith('get ') && 
            !cleanTrimmed.startsWith('factory ') && !cleanTrimmed.startsWith('operator ')) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'warning', 
              message: "always_declare_return_types: Specify return type for functions and methods.",
              rule: 'always_declare_return_types'
            });
        }
    }

    // [avoid_types_as_parameter_names]
    if (cleanTrimmed.match(/\b(int|String|bool|double|num|void|dynamic)\s+(int|String|bool|double|num|void|dynamic)\b/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'error', 
          message: "avoid_types_as_parameter_names: Parameter name should not be a type name.",
          rule: 'avoid_types_as_parameter_names'
        });
    }

    // [avoid_return_types_on_setters]
    if (cleanTrimmed.startsWith('void set ')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "avoid_return_types_on_setters: Setters always return void, no need to specify.",
          rule: 'avoid_return_types_on_setters'
        });
    }

    // [annotate_overrides]
    const methodMatch = cleanTrimmed.match(/^\s*(\w+)\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\(/);
    if (methodMatch && !cleanTrimmed.includes('@override') && 
        (methodMatch[1] === 'bool' || methodMatch[1] === 'String' || methodMatch[1] === 'int')) {
      // Common override candidates: toString, hashCode, operator ==
      const methodNameMatch = cleanTrimmed.match(/\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*\(/);
      if (methodNameMatch && 
          (methodNameMatch[1] === 'toString' || 
           methodNameMatch[1] === 'hashCode' || 
           methodNameMatch[1].includes('operator'))) {
        // Check if previous line has @override
        const prevLine = i > 1 ? doc.line(i - 1).text.trim() : '';
        if (!prevLine.includes('@override')) {
          diagnostics.push({ 
            from: startPos, to: line.to, severity: 'info', 
            message: "annotate_overrides: Missing @override annotation.",
            rule: 'annotate_overrides'
          });
        }
      }
    }

    // [prefer_function_declarations_over_variables]
    if (cleanTrimmed.match(/(final|var)\s+\w+\s*=\s*\([^)]*\)\s*=>/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "prefer_function_declarations_over_variables: Use function declaration instead of variable.",
          rule: 'prefer_function_declarations_over_variables'
        });
    }

    // [avoid_init_to_null]
    if (cleanTrimmed.match(/=\s*null\s*;/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "avoid_init_to_null: Redundant initialization to null.",
          rule: 'avoid_init_to_null'
        });
    }

    // [avoid_final_parameters]
    if (cleanTrimmed.match(/^\s*final\s+\w+\s+\w+/)) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "avoid_final_parameters: Avoid final for parameter declarations.",
          rule: 'avoid_final_parameters'
        });
    }

    // [prefer_final_parameters]
    if (cleanTrimmed.match(/^\s*\w+\s+\w+\s*,/) && !cleanTrimmed.includes('final')) {
      // This is tricky without full context, but we can flag parameters that look like they could be final
    }

    // [omit_local_variable_types]
    if (cleanTrimmed.match(/^\s*(int|String|bool|double|List|Map|Set)\s+[a-z]/)) {
      const varTypeMatch = cleanTrimmed.match(/^\s*(\w+)\s+([a-z][a-zA-Z0-9_]*)/);
      if (varTypeMatch && !cleanTrimmed.includes('=')) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "omit_local_variable_types: Omit type annotation for local variables when type can be inferred.",
          rule: 'omit_local_variable_types'
        });
      }
    }

    // [always_specify_types]
    // This rule contradicts omit_local_variable_types, so we need configuration
    // We'll implement based on a configuration flag
    const preferExplicitTypes = false; // Set based on user preference
    if (preferExplicitTypes && cleanTrimmed.match(/^\s*(var|final)\s+[a-z]/)) {
      const hasType = cleanTrimmed.match(/^\s*(var|final)\s+[a-z]/);
      if (hasType) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'info', 
          message: "always_specify_types: Specify type annotations explicitly.",
          rule: 'always_specify_types'
        });
      }
    }

    // [hash_and_equals]
    if (hasEqualsOperator && !hasHashCodeGetter) {
      // Check if we're still in the same class
      if (currentClass) {
        diagnostics.push({ 
          from: startPos, to: line.to, severity: 'warning', 
          message: "hash_and_equals: Always override hashCode if overriding ==.",
          rule: 'hash_and_equals'
        });
      }
    }

    // [avoid_equals_and_hash_code_on_mutable_classes]
    if ((hasEqualsOperator || hasHashCodeGetter) && currentClass && !isImmutableClass) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'warning', 
        message: "avoid_equals_and_hash_code_on_mutable_classes: Avoid overloading == and hashCode on mutable classes.",
        rule: 'avoid_equals_and_hash_code_on_mutable_classes'
      });
    }

    // =================================================================
    // G. IMPORTS & DIRECTIVES
    // =================================================================

    // [always_use_package_imports]
    if (code.includes("import '../") && code.includes("'lib/")) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "always_use_package_imports: Use package imports for files in lib/.",
        rule: 'always_use_package_imports'
      });
    }

    // [avoid_relative_lib_imports]
    if (code.includes("import 'package:") && code.includes("/../")) {
         diagnostics.push({ 
           from: startPos, to: line.to, severity: 'warning', 
           message: "avoid_relative_lib_imports: Don't use .. inside package imports.",
           rule: 'avoid_relative_lib_imports'
         });
    }
    
    // [duplicate_import] - custom rule
    if (code.startsWith('import ')) {
        const importMatch = code.match(/import\s+['"]([^'"]+)['"]/);
        if (importMatch) {
          const path = importMatch[1];
          if (importedLibraries.has(path)) {
            diagnostics.push({ 
              from: startPos, to: line.to, severity: 'warning', 
              message: "Duplicate import detected.",
              rule: 'duplicate_import'
            });
          }
          importedLibraries.add(path);
        }
    }

    // [prefer_relative_imports]
    if (code.includes("import 'package:") && code.includes(currentClass || '')) {
      // This would need project structure knowledge
    }

    // =================================================================
    // H. DART 3, PATTERNS & MODIFIERS
    // =================================================================
    
    // [use_enums]
    if (cleanTrimmed.match(/class\s+\w+\s*{/) && 
        cleanTrimmed.includes('static const') && 
        cleanTrimmed.includes('int')) {
      // Pattern for enum-like classes
      for (let j = i + 1; j <= Math.min(i + 10, lines); j++) {
        const nextLine = doc.line(j).text.trim();
        if (nextLine.includes('static const int')) {
          diagnostics.push({ 
            from: startPos, to: line.to, severity: 'info', 
            message: "use_enums: Consider using enum instead of class with static const int fields.",
            rule: 'use_enums'
          });
          break;
        }
      }
    }

    // [use_super_parameters]
    if (cleanTrimmed.includes('super.') && cleanTrimmed.includes(':')) {
      // Pattern for super constructor calls that could use super parameters
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "use_super_parameters: Consider using super parameters syntax.",
        rule: 'use_super_parameters'
      });
    }

    // [use_raw_strings]
    if (code.includes('\\\\') && code.includes("'")) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "use_raw_strings: Consider using raw strings (r'') to avoid escape sequences.",
        rule: 'use_raw_strings'
      });
    }

    // [unnecessary_raw_strings]
    if (code.match(/r'[^\\']*'/) && !code.includes('\\')) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "unnecessary_raw_strings: Raw string unnecessary (no escape sequences).",
        rule: 'unnecessary_raw_strings'
      });
    }

    // [no_wildcard_variable_uses]
    if (cleanTrimmed.match(/\b_\s*[=,)/]/) && !cleanTrimmed.includes('_(')) {
      // Check if _ is being used as a variable name
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "no_wildcard_variable_uses: '_' is a wildcard pattern, avoid using as variable name.",
        rule: 'no_wildcard_variable_uses'
      });
    }

    // [unnecessary_late]
    if (cleanTrimmed.includes('late ') && cleanTrimmed.includes(' = ')) {
      diagnostics.push({ 
        from: startPos, to: line.to, severity: 'info', 
        message: "unnecessary_late: late modifier unnecessary for initialized variables.",
        rule: 'unnecessary_late'
      });
    }

  } // End Line Loop

  // =================================================================
  // I. POST-PROCESSING CHECKS
  // =================================================================
  
  // Check for missing hashCode when equals is defined
  // This requires scanning the entire document for class patterns
  
  // Check for exhaustive switch cases (simplified)
  // This would require parsing enums and their usage

  return diagnostics;
});

// Configuration function for the linter
export function configureDartLinter(options = {}) {
  const config = {
    // Rule categories to enable
    enableCoreRules: options.enableCoreRules !== false,
    enableFlutterRules: options.enableFlutterRules !== false,
    enableStyleRules: options.enableStyleRules !== false,
    enableNullSafetyRules: options.enableNullSafetyRules !== false,
    
    // Specific rule overrides
    disabledRules: new Set(options.disabledRules || []),
    enabledRules: new Set(options.enabledRules || []),
    
    // Thresholds
    maxLineLength: options.maxLineLength || 80,
    strictMode: options.strictMode || false
  };
  
  return config;
}

// Helper to get rule descriptions
export function getDartLinterRuleInfo(ruleName) {
  const linter = new DartLinterRules();
  const rule = linter.rules.rules[ruleName];
  if (rule) {
    return {
      name: ruleName,
      description: rule.description,
      category: rule.category,
      hasQuickFix: rule.hasQuickFix || false
    };
  }
  return null;
}

// Generate analysis_options.yaml based on enabled rules
export function generateAnalysisOptionsFromDiagnostics(diagnostics) {
  const linter = new DartLinterRules();
  const enabledRules = new Set();
  const disabledRules = new Set();
  
  // Extract unique rules from diagnostics
  diagnostics.forEach(d => {
    if (d.rule) {
      if (d.severity === 'error' || d.severity === 'warning') {
        enabledRules.add(d.rule);
      }
    }
  });
  
  return linter.generateAnalysisOptions(Array.from(enabledRules), Array.from(disabledRules));
}

