<template>
  <div class="app-container home">
    <!--
      首页看板占位，统计卡片接入后替换这一块
      计划卡片：今日打卡地点数量、今日最多人打卡地点、近 7 日与近 30 日新增旅行记录数量
    -->
    <el-card shadow="never">
      <el-empty description="首页数据看板待接入" />
    </el-card>
  </div>
</template>

<style lang="scss" scoped>
.home {
  padding: 20px;

  .el-card {
    min-height: 360px;
  }
}
</style>
