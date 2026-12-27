"""续传已验证的 Windows CUDA wheel，不重复下载已成功的分块。"""
from download import fetch

if __name__ == "__main__":
    fetch(
        "https://download.pytorch.org/whl/cu124/torch-2.5.1%2Bcu124-cp311-cp311-win_amd64.whl",
        "runtimes/torch-2.5.1+cu124-cp311-cp311-win_amd64.whl",
        "6c8a7003ef1327479ede284b6e5ab3527d3900c2b2d401af15bcc50f2245a59f",
        2510750521,
    )
