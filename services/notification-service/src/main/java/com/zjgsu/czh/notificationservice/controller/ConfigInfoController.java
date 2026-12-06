package com.zjgsu.czh.notificationservice.controller;

import com.zjgsu.czh.notificationservice.config.NotificationServiceConfigProperties;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
public class ConfigInfoController {

    private final NotificationServiceConfigProperties properties;
    private final Environment environment;

    public ConfigInfoController(
            NotificationServiceConfigProperties properties,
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
        values.put("app.messaging.exchange",
                properties.getMessaging().getExchange());
        values.put("app.messaging.queue",
                properties.getMessaging().getQueue());
        values.put("app.messaging.routing-key",
                properties.getMessaging().getRoutingKey());
        values.put("app.messaging.dead-letter-queue",
                properties.getMessaging().getDeadLetterQueue());

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("service", "notification-service");
        body.put("dataId", "notification-service-" + appEnv + ".yaml");
        body.put("group", environment.getProperty(
                "spring.cloud.nacos.config.group", "PERSONAL_GROUP"));
        body.put("values", values);
        return body;
    }
}
