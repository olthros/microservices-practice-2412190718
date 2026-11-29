package com.zjgsu.czh.courseservice.controller;

import com.zjgsu.czh.courseservice.config.CourseServiceConfigProperties;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
public class ConfigInfoController {

    private final CourseServiceConfigProperties properties;
    private final Environment environment;

    public ConfigInfoController(
            CourseServiceConfigProperties properties,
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
        values.put("spring.datasource.hikari.maximum-pool-size",
                environment.getProperty(
                        "spring.datasource.hikari.maximum-pool-size", "10"));
        values.put("logging.level.com.zjgsu.czh.courseservice",
                environment.getProperty(
                        "logging.level.com.zjgsu.czh.courseservice", "INFO"));

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("service", "course-service");
        body.put("dataId", "course-service-" + appEnv + ".yaml");
        body.put("group", environment.getProperty(
                "spring.cloud.nacos.config.group", "PERSONAL_GROUP"));
        body.put("values", values);
        return body;
    }
}
