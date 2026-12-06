package com.zjgsu.czh.bookingservice.controller;

import com.zjgsu.czh.bookingservice.config.BookingServiceConfigProperties;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
public class ConfigInfoController {

    private final BookingServiceConfigProperties properties;
    private final Environment environment;

    public ConfigInfoController(
            BookingServiceConfigProperties properties,
            Environment environment) {
        this.properties = properties;
        this.environment = environment;
    }

    @GetMapping("/api/config")
    public Map<String, Object> config() {
        String appEnv = environment.getProperty("APP_CONFIG_ENV", "dev");

        Map<String, Object> values = new LinkedHashMap<>();
        values.put("app.env", properties.getEnv());
        values.put("app.config.marker", properties.getConfig().getMarker());
        values.put("app.booking.enabled", properties.getBooking().isEnabled());
        values.put("app.booking.message", properties.getBooking().getMessage());
        values.put("app.messaging.exchange",
                properties.getMessaging().getExchange());
        values.put("app.messaging.routing-key",
                properties.getMessaging().getRoutingKey());
        values.put("app.feign.connect-timeout",
                properties.getFeign().getConnectTimeout());
        values.put("app.feign.read-timeout",
                properties.getFeign().getReadTimeout());
        values.put("spring.cloud.openfeign.client.config.default.read-timeout",
                environment.getProperty(
                        "spring.cloud.openfeign.client.config.default.read-timeout",
                        "2000"));
        values.put("logging.level.com.zjgsu.czh.bookingservice",
                environment.getProperty(
                        "logging.level.com.zjgsu.czh.bookingservice", "INFO"));

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("service", "booking-service");
        body.put("dataId", "booking-service-" + appEnv + ".yaml");
        body.put("group", environment.getProperty(
                "spring.cloud.nacos.config.group", "PERSONAL_GROUP"));
        body.put("values", values);
        return body;
    }
}
