package com.zjgsu.czh.courseservice.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

/**
 * 从 Nacos 配置中心导入的非敏感配置（app.*）。
 */
@Component
@ConfigurationProperties(prefix = "app")
public class CourseServiceConfigProperties {

    private String env = "unknown";
    private Config config = new Config();

    public String getEnv() {
        return env;
    }

    public void setEnv(String env) {
        this.env = env;
    }

    public Config getConfig() {
        return config;
    }

    public void setConfig(Config config) {
        this.config = config;
    }

    public static class Config {
        private String marker = "not-from-nacos";

        public String getMarker() {
            return marker;
        }

        public void setMarker(String marker) {
            this.marker = marker;
        }
    }
}
