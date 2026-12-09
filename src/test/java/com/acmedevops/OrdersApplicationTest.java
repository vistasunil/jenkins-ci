package com.acmedevops;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

class OrdersApplicationTest {

    @Test
    void testHealthEndpoint() {

        OrdersApplication app = new OrdersApplication();

        assertEquals("UP", app.health());
    }

    @Test
    void testHomeEndpoint() {

        OrdersApplication app = new OrdersApplication();

        assertEquals(
            "Orders API is running!",
            app.home()
        );
    }
}
