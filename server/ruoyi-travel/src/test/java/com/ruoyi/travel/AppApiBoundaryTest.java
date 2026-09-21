package com.ruoyi.travel;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.SpringBootConfiguration;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;
import com.ruoyi.travel.config.AppApiSecurityConfig;
import com.ruoyi.travel.controller.AppHealthController;

import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 防止以后新增 APP 接口时误放行匿名用户或管理员身份 */
@WebMvcTest(AppHealthController.class)
class AppApiBoundaryTest {

    // 通过实际过滤器链验证路由的访问边界
    @Autowired
    private MockMvc mvc;

    @SpringBootConfiguration
    @Import({AppHealthController.class, AppApiSecurityConfig.class})
    static class TestApplication {
    }

    @Test
    void healthIsPublic() throws Exception {
        mvc.perform(get("/app-api/v1/health"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.code").value(200))
                .andExpect(jsonPath("$.data.stage").value("foundation"));
    }

    @Test
    void privateRoutesRejectAnonymousUsers() throws Exception {
        mvc.perform(get("/app-api/v1/trips"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void adminIdentityDoesNotUnlockAppRoutes() throws Exception {
        mvc.perform(get("/app-api/v1/trips").with(user("admin").roles("ADMIN")))
                .andExpect(status().isForbidden());
    }
}
