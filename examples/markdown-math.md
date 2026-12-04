# Markdown 与公式验收

| 项目 | 预期 |
| --- | --- |
| 标题与表格 | 带颜色和对齐 |
| 公式 | 分式、极限与外框 |

![本地图片](./markdown-image.png)

$$
a r c t a n x = x - \frac{1}{3} x^{3} + o \left(x^{3}\right)
$$

$$
\frac{1}{1 - x} = 1 + x + x^{2} + \cdots + x^{n} + o \left(x^{n}\right)
$$

$$
\frac{1}{1 + x} = 1 - x + x^{2} + \cdots + \left(\right. - 1 \left.\right)^{n} x^{n} + o \left(x^{n}\right)
$$

$$
\left(\right. 1 + x \left.\right)^{m} = 1 + m x + \frac{m \left(m - 1\right)}{2 !} x^{2} + \cdots + \frac{m \left(m - 1\right) \cdots \left(m - n + 1\right)}{n !} x^{n} + o \left(x^{n}\right)
$$

### 洛必达
计算极限时，如果直接代入后出现：

$$
\frac{0}{0}
$$

或者：

$$
\frac{\infty}{\infty}
$$
就可以

$$
\boxed{
\lim_{x\to a}\frac{f(x)}{g(x)}
=
\lim_{x\to a}\frac{f'(x)}{g'(x)}
}
$$
### 夹逼
如果在某个范围内有：

$$
g(x)\leq f(x)\leq h(x)
$$

并且：

$$
\lim_{x\to a}g(x)
=\lim_{x\to a}h(x)=L
$$

那么：
