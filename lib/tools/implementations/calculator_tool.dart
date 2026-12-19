/// Safe arithmetic calculator tool.
///
/// Evaluates mathematical expressions without using `eval` or `dart:mirrors`.
/// Implements a recursive-descent parser supporting:
///   +  −  *  /  (  )  ^ (power)  unary minus
///   integer and decimal literals
///
/// Intentionally bounded:
///   - No variables, no functions, no trigonometry
///   - No string input execution
///   - No file system or network access
///   - Division by zero returns an error result
///   - Maximum expression length: 512 characters
///
/// Security: accepts no side-effectful operations.
/// Arguments cannot escalate permissions.
library;

import '../tool_definition_ext.dart';
import '../tool_execution_request.dart';
import '../tool_execution_result.dart';
import '../tool_permission.dart';
import '../tool_registry.dart';
import 'package:chattybot/providers/ai_provider.dart' show ToolDefinition;

// ═══════════════════════════════════════════════════════════════════════════
// TOOL DEFINITION
// ═══════════════════════════════════════════════════════════════════════════

/// The [ToolEntry] for the calculator. Register this with [ToolRegistry].
final calculatorEntry = ToolEntry(
  definition: ToolDefinition(
    name: 'calculator',
    description:
        'Evaluates a mathematical expression and returns the numeric result. '
        'Supports: +, -, *, /, ^ (power), parentheses, integers and decimals. '
        'Example: "3 * (4 + 2) / 2" → "9.0"',
    parameters: {
      'type': 'object',
      'properties': {
        'expression': {
          'type': 'string',
          'description':
              'The arithmetic expression to evaluate. '
              'Must not contain variables, functions, or code.',
        },
      },
      'required': ['expression'],
      'additionalProperties': false,
    },
  ),
  permission: ToolPermission.readOnly,
  category: ToolCategory.computation,
  requiresConfirmation: false,
);

/// The [ToolHandler] for the calculator.
Future<ToolExecutionResult> calculatorHandler(
  ToolExecutionRequest request,
  ToolCancellationToken token,
) async {
  final expr = request.arguments['expression'] as String?;
  if (expr == null || expr.trim().isEmpty) {
    return ToolExecutionResult.failed(
      callId: request.callId,
      toolName: request.toolName,
      error: ToolExecutionError.invalidArguments(
        request.toolName,
        '"expression" must be a non-empty string.',
      ),
    );
  }

  if (expr.length > 512) {
    return ToolExecutionResult.failed(
      callId: request.callId,
      toolName: request.toolName,
      error: ToolExecutionError.invalidArguments(
        request.toolName,
        'Expression exceeds maximum length of 512 characters.',
      ),
    );
  }

  try {
    final result = _Calculator().evaluate(expr.trim());
    if (result.isNaN) {
      return ToolExecutionResult.success(
        callId: request.callId,
        toolName: request.toolName,
        output: 'Error: expression produced NaN.',
      );
    }
    if (result.isInfinite) {
      return ToolExecutionResult.success(
        callId: request.callId,
        toolName: request.toolName,
        output: 'Error: division by zero.',
      );
    }
    // Format: drop trailing .0 for whole numbers.
    final formatted = result == result.truncateToDouble()
        ? result.toInt().toString()
        : result.toString();
    return ToolExecutionResult.success(
      callId: request.callId,
      toolName: request.toolName,
      output: formatted,
      structuredOutput: {'result': result, 'expression': expr},
    );
  } catch (e) {
    return ToolExecutionResult.success(
      callId: request.callId,
      toolName: request.toolName,
      output: 'Error: $e',
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// RECURSIVE-DESCENT PARSER
// ═══════════════════════════════════════════════════════════════════════════

/// A simple recursive-descent arithmetic evaluator.
///
/// Grammar (highest → lowest precedence):
///   expr   := term (('+' | '-') term)*
///   term   := power (('*' | '/') power)*
///   power  := unary ('^' unary)*
///   unary  := '-' unary | primary
///   primary:= NUMBER | '(' expr ')'
class _Calculator {
  late String _input;
  late int _pos;

  double evaluate(String expression) {
    _input = expression;
    _pos = 0;
    _skipWhitespace();
    final result = _expr();
    _skipWhitespace();
    if (_pos < _input.length) {
      throw 'Unexpected character "${_input[_pos]}" at position $_pos.';
    }
    return result;
  }

  void _skipWhitespace() {
    while (_pos < _input.length && _input[_pos] == ' ') {
      _pos++;
    }
  }

  double _expr() {
    var result = _term();
    _skipWhitespace();
    while (_pos < _input.length &&
        (_input[_pos] == '+' || _input[_pos] == '-')) {
      final op = _input[_pos++];
      _skipWhitespace();
      final right = _term();
      result = op == '+' ? result + right : result - right;
      _skipWhitespace();
    }
    return result;
  }

  double _term() {
    var result = _power();
    _skipWhitespace();
    while (_pos < _input.length &&
        (_input[_pos] == '*' || _input[_pos] == '/')) {
      final op = _input[_pos++];
      _skipWhitespace();
      final right = _power();
      result = op == '*' ? result * right : result / right;
      _skipWhitespace();
    }
    return result;
  }

  double _power() {
    var base = _unary();
    _skipWhitespace();
    if (_pos < _input.length && _input[_pos] == '^') {
      _pos++;
      _skipWhitespace();
      final exp = _unary(); // right-associative
      return _pow(base, exp);
    }
    return base;
  }

  double _unary() {
    _skipWhitespace();
    if (_pos < _input.length && _input[_pos] == '-') {
      _pos++;
      return -_unary();
    }
    return _primary();
  }

  double _primary() {
    _skipWhitespace();
    if (_pos >= _input.length) {
      throw 'Unexpected end of expression.';
    }
    if (_input[_pos] == '(') {
      _pos++; // consume '('
      final result = _expr();
      _skipWhitespace();
      if (_pos >= _input.length || _input[_pos] != ')') {
        throw 'Missing closing parenthesis.';
      }
      _pos++; // consume ')'
      return result;
    }
    return _number();
  }

  double _number() {
    final start = _pos;
    while (_pos < _input.length &&
        (_input[_pos] == '.' ||
            (_input[_pos].codeUnitAt(0) >= 48 &&
                _input[_pos].codeUnitAt(0) <= 57))) {
      _pos++;
    }
    if (_pos == start) {
      throw 'Expected a number at position $_pos '
          'but found "${_pos < _input.length ? _input[_pos] : "end"}"';
    }
    final str = _input.substring(start, _pos);
    final val = double.tryParse(str);
    if (val == null) throw 'Invalid number: "$str"';
    return val;
  }

  double _pow(double base, double exp) {
    if (exp == 0) return 1;
    if (exp < 0) return 1.0 / _pow(base, -exp);
    // Integer exponent fast path.
    if (exp == exp.truncateToDouble() && exp > 0 && exp <= 1000) {
      double result = 1;
      int e = exp.toInt();
      while (e > 0) {
        if (e.isOdd) result *= base;
        base *= base;
        e >>= 1;
      }
      return result;
    }
    // Fallback: use logarithms.
    return _expLog(base, exp);
  }

  double _expLog(double base, double exp) {
    if (base == 0) return 0;
    if (base < 0 && exp != exp.truncateToDouble()) {
      throw 'Cannot raise a negative number to a fractional power.';
    }
    final sign = base < 0 ? (exp.toInt().isOdd ? -1.0 : 1.0) : 1.0;
    return sign * _expNatural(_absLog(base.abs()) * exp);
  }

  // Natural logarithm via series (sufficient for bounded inputs).
  double _absLog(double x) {
    if (x <= 0) throw 'Logarithm undefined for non-positive numbers.';
    // Reduce x to (0.5, 1.5) range.
    int k = 0;
    while (x > 1.5) {
      x /= 2;
      k++;
    }
    while (x < 0.5) {
      x *= 2;
      k--;
    }
    // ln(1+u) series: u - u²/2 + u³/3 - …
    final u = x - 1;
    double sum = 0, term = u;
    for (int n = 1; n <= 30; n++) {
      sum += term / n;
      term *= -u;
    }
    return sum + k * 0.6931471805599453;
  }

  double _expNatural(double x) {
    // e^x via Taylor series — only accurate for small x.
    if (x.abs() > 700) return x > 0 ? double.infinity : 0.0;
    double result = 1, term = 1;
    for (int n = 1; n <= 50; n++) {
      term *= x / n;
      result += term;
      if (term.abs() < 1e-15) break;
    }
    return result;
  }
}
