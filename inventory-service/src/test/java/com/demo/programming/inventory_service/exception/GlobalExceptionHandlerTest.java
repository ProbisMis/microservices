package com.demo.programming.inventory_service.exception;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.servlet.resource.NoResourceFoundException;

import static org.assertj.core.api.Assertions.assertThat;

class GlobalExceptionHandlerTest {

    private final GlobalExceptionHandler handler = new GlobalExceptionHandler();
    private final MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/inventory");

    @Test
    void unknownPath_returns404() {
        var response = handler.handleGenericException(
                new NoResourceFoundException(HttpMethod.GET, "nope"), request);
        assertThat(response.getStatusCode().value()).isEqualTo(404);
        assertThat(response.getBody().status()).isEqualTo(404);
    }

    @Test
    void missingParam_returns400() {
        var response = handler.handleGenericException(
                new MissingServletRequestParameterException("sku-code", "List"), request);
        assertThat(response.getStatusCode().value()).isEqualTo(400);
    }

    @Test
    void unexpectedException_stillReturns500() {
        var response = handler.handleGenericException(new IllegalStateException("boom"), request);
        assertThat(response.getStatusCode().value()).isEqualTo(500);
        assertThat(response.getBody().message()).isEqualTo("An unexpected error occurred");
    }
}
