package httpapi

import (
	"encoding/json"
	"net/http"
)

// Standard API error codes shared with the Flutter client contract.
const (
	ErrCodeValidation  = "validation_error"
	ErrCodeNotFound    = "not_found"
	ErrCodeRateLimited = "rate_limited"
	ErrCodeOffRoute    = "off_route"
	ErrCodeImmobile    = "immobile"
	ErrCodeInternal    = "internal_error"
)

// ErrorBody represents the inner error object in the API error envelope.
type ErrorBody struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

// ErrorResponse is the standard JSON envelope for all non-2xx API errors.
type ErrorResponse struct {
	Error ErrorBody `json:"error"`
}

// WriteJSON encodes payload as JSON and writes it with the given HTTP status code.
func WriteJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

// WriteError writes a standardized JSON error envelope response.
func WriteError(w http.ResponseWriter, status int, code, message string) {
	WriteJSON(w, status, ErrorResponse{
		Error: ErrorBody{
			Code:    code,
			Message: message,
		},
	})
}
