package com.zjgsu.czh.userservice.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

/**
 * 从 Nacos 配置中心导入的非敏感配置（app.*）。
 * Nacos 中的配置在运行期变更后，Spring Cloud 会重新绑定本 Bean 的字段，
 * 因此注入本 Bean 的组件无需重启即可读到新值。
 */
@Component
@ConfigurationProperties(prefix = "app")
public class UserServiceConfigProperties {

    private String env = "unknown";
    private Config config = new Config();
    private Jwt jwt = new Jwt();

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

    public Jwt getJwt() {
        return jwt;
    }

    public void setJwt(Jwt jwt) {
        this.jwt = jwt;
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

    public static class Jwt {
        private long ttlMinutes = 120;
        private String issuer = "user-service";

        public long getTtlMinutes() {
            return ttlMinutes;
        }

        public void setTtlMinutes(long ttlMinutes) {
            this.ttlMinutes = ttlMinutes;
        }

        public String getIssuer() {
            return issuer;
        }

        public void setIssuer(String issuer) {
            this.issuer = issuer;
        }
    }
}
