# 放苹果两张根证书的地方（可选）。都是公开的证书，不是密钥。
#  - Apple_App_Attestation_Root_CA.pem：验设备（App Attest）用
#  - AppleRootCA-G3.cer：验订阅凭据、苹果的回包、苹果的服务器通知用（Apple Root CA - G3）
# 放在这里，docker build 就直接用它、不走网络；没放的话构建时从 https://www.apple.com/certificateauthority/ 取。
# 核对指纹见 README 第 3 节与「订阅」一节。⛔ 私钥（.p8）不放这里，放 relay/secrets/。
