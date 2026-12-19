/// Base class for all application-level errors.
/// Every service method throws one of these — never a raw DioException or
/// JSON parse error reaches the UI unwrapped.
sealed class AppError implements Exception {
  final String userMessage;
  const AppError(this.userMessage);

  @override
  String toString() => 'AppError($runtimeType): $userMessage';
}

// ── Network / connectivity ────────────────────────────────────────────────────

class NetworkError extends AppError {
  const NetworkError([
    super.message = 'Network error. Check your connection and try again.',
  ]);
}

// ── Authentication ────────────────────────────────────────────────────────────

class AuthError extends AppError {
  const AuthError([
    super.message = 'Invalid or missing API key. Go to Settings to update it.',
  ]);
}

// ── Rate limiting ─────────────────────────────────────────────────────────────

class RateLimitError extends AppError {
  const RateLimitError([
    super.message = 'Rate limit reached. Please wait a moment and try again.',
  ]);
}

// ── Response parsing ──────────────────────────────────────────────────────────

class ParseError extends AppError {
  const ParseError([
    super.message = 'Unexpected response format from the API.',
  ]);
}

// ── Context / token limits ────────────────────────────────────────────────────

class ContextLimitError extends AppError {
  const ContextLimitError([
    super.message =
        'This conversation is too long for the selected model. '
        'Start a new conversation or delete some messages.',
  ]);
}

// ── Import ────────────────────────────────────────────────────────────────────

class ImportError extends AppError {
  const ImportError(super.message);
}

// ── Provider availability ─────────────────────────────────────────────────────

class ProviderUnavailableError extends AppError {
  const ProviderUnavailableError([
    super.message = 'The provider is currently unavailable.',
  ]);
}

// ── Model availability ────────────────────────────────────────────────────────

class ModelUnavailableError extends AppError {
  const ModelUnavailableError([
    super.message = 'The selected model is not available.',
  ]);
}

// ── Unsupported capability ────────────────────────────────────────────────────

class UnsupportedCapabilityError extends AppError {
  const UnsupportedCapabilityError([
    super.message = 'The selected model does not support this capability.',
  ]);
}

// ── Cancellation ─────────────────────────────────────────────────────────────

class CancelledError extends AppError {
  const CancelledError([super.message = 'The request was cancelled.']);
}

// ── Model discovery ───────────────────────────────────────────────────────────

class ModelDiscoveryError extends AppError {
  const ModelDiscoveryError([
    super.message = 'Could not fetch the model list. Showing cached results.',
  ]);
}

// ── Unknown provider ──────────────────────────────────────────────────────────

class UnknownProviderError extends AppError {
  const UnknownProviderError([
    super.message = 'Unknown or unconfigured provider.',
  ]);
}

// ── Invalid request ───────────────────────────────────────────────────────────

class InvalidRequestError extends AppError {
  const InvalidRequestError([
    super.message = 'Invalid request. Check your parameters.',
  ]);
}

// ── Credential missing ────────────────────────────────────────────────────────

class MissingCredentialError extends AppError {
  const MissingCredentialError([
    super.message =
        'No credential configured for this provider. Go to Settings to add one.',
  ]);
}
