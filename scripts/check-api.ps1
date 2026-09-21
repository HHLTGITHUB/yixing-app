param([string]$BaseUrl = 'http://127.0.0.1:18089')
$ErrorActionPreference = 'Stop'
# 这里只验证框架接口，不代替 APP 登录与业务验收
$health = Invoke-RestMethod "$BaseUrl/app-api/v1/health" -TimeoutSec 15
if ($health.code -ne 200 -or $health.data.stage -ne 'foundation') { throw 'APP 存活接口返回不符合契约' }
$privateRoute = Invoke-WebRequest "$BaseUrl/app-api/v1/trips" -SkipHttpErrorCheck -TimeoutSec 15
if ($privateRoute.StatusCode -ne 401) { throw '匿名 APP 请求没有被预期拦截' }
$captcha = Invoke-RestMethod "$BaseUrl/captchaImage" -TimeoutSec 15
if ($captcha.code -ne 200 -or -not $captcha.captchaEnabled -or -not $captcha.img) { throw '管理端验证码接口异常' }
$openApi = Invoke-RestMethod "$BaseUrl/v3/api-docs/app" -TimeoutSec 15
if (-not $openApi.paths.'/app-api/v1/health') { throw 'APP OpenAPI 缺少存活接口' }
Write-Output 'PASS: APP 存活接口、匿名拦截、管理端验证码、APP OpenAPI'
