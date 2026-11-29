package com.zjgsu.czh.bookingservice.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

/**
 * 从 Nacos 配置中心导入的非敏感配置（app.*）。
 * 其中 app.booking.enabled 是动态业务开关：在 Nacos 中修改后无需重启即可生效。
 */
@Component
@ConfigurationProperties(prefix = "app")
public class BookingServiceConfigProperties {

    private String env = "unknown";
    private Config config = new Config();
    private Booking booking = new Booking();
    private Feign feign = new Feign();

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

    public Booking getBooking() {
        return booking;
    }

    public void setBooking(Booking booking) {
        this.booking = booking;
    }

    public Feign getFeign() {
        return feign;
    }

    public void setFeign(Feign feign) {
        this.feign = feign;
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

    public static class Booking {
        private boolean enabled = true;
        private String message = "预约功能正常";

        public boolean isEnabled() {
            return enabled;
        }

        public void setEnabled(boolean enabled) {
            this.enabled = enabled;
        }

        public String getMessage() {
            return message;
        }

        public void setMessage(String message) {
            this.message = message;
        }
    }

    public static class Feign {
        private int connectTimeout = 2000;
        private int readTimeout = 2000;

        public int getConnectTimeout() {
            return connectTimeout;
        }

        public void setConnectTimeout(int connectTimeout) {
            this.connectTimeout = connectTimeout;
        }

        public int getReadTimeout() {
            return readTimeout;
        }

        public void setReadTimeout(int readTimeout) {
            this.readTimeout = readTimeout;
        }
    }
}
