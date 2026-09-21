package com.ruoyi.travel.controller;

import java.util.Map;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import com.ruoyi.common.core.domain.AjaxResult;

/** APP 接口存活检查，不代表定位和同步业务已经实现 */
@RestController
@RequestMapping("/app-api/v1")
public class AppHealthController {

    @GetMapping("/health")
    public AjaxResult health() {
        // 复用若依响应结构，让移动端只维护一套解析规则
        return AjaxResult.success(Map.of(
                "status", "UP",
                "service", "yixing-api",
                "stage", "foundation"));
    }
}
