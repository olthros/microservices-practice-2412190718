package com.zjgsu.czh.gatewayservice.controller;

import com.zjgsu.czh.gatewayservice.config.GatewayServiceConfigProperties;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
public class ConfigInfoController {

    private final GatewayServiceConfigProperties properties;
    private final Environment environment;

    public ConfigInfoController(
            GatewayServiceConfigProperties properties,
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
        values.put("app.jwt.issuer", properties.getJwt().getIssuer());
        values.put("logging.level.org.springframework.cloud.gateway",
                environment.getProperty(
                        "logging.level.org.springframework.cloud.gateway", "INFO"));

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("service", "gateway-service");
        body.put("dataId", "gateway-service-" + appEnv + ".yaml");
        body.put("group", environment.getProperty(
                "spring.cloud.nacos.config.group", "PERSONAL_GROUP"));
        body.put("values", values);
        return body;
    }
}
