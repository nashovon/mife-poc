package com.mife.mock.exception;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.servlet.resource.NoResourceFoundException;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

@ControllerAdvice
public class GlobalExceptionHandler {

    @ExceptionHandler(NoResourceFoundException.class)
    public ResponseEntity<Map<String, Object>> handleNotFound(NoResourceFoundException ex) {
        Map<String, Object> error = new LinkedHashMap<>();
        error.put("error", "Resource not found");
        error.put("message", ex.getMessage());
        error.put("code", 404);
        error.put("timestamp", Instant.now().toString());
        error.put("service", "mock-southbound");
        return ResponseEntity.status(HttpStatus.NOT_FOUND).body(error);
    }

    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<Map<String, Object>> handleBadRequest(IllegalArgumentException ex) {
        Map<String, Object> error = new LinkedHashMap<>();
        error.put("error", "Bad request");
        error.put("message", ex.getMessage());
        error.put("code", 400);
        error.put("timestamp", Instant.now().toString());
        error.put("service", "mock-southbound");
        return ResponseEntity.status(HttpStatus.BAD_REQUEST).body(error);
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<Map<String, Object>> handleGenericException(Exception ex) {
        System.err.println("Unhandled exception in mock-backend: " + ex.getMessage());
        ex.printStackTrace();

        Map<String, Object> error = new LinkedHashMap<>();
        error.put("error", "Internal server error");
        error.put("message", ex.getMessage());
        error.put("code", 500);
        error.put("timestamp", Instant.now().toString());
        error.put("service", "mock-southbound");
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(error);
    }
}
