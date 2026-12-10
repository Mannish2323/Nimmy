"""
Nimmy Playwright Browser Control Module
Provides autonomous web browsing, page navigation, and interaction capabilities.
"""

import asyncio
import logging
from typing import Optional
from pathlib import Path

from playwright.async_api import async_playwright, Browser, Page, Playwright
from livekit.agents import RunContext, function_tool

logger = logging.getLogger("nimmy.browser")

# Path to screenshots
WORKSPACE_DIR = (Path(__file__).resolve().parent.parent / "nimmy_workspace").resolve()
WORKSPACE_DIR.mkdir(parents=True, exist_ok=True)


class BrowserManager:
    """Manages an active Playwright browser instance across tool calls."""

    _instance: Optional["BrowserManager"] = None

    def __init__(self):
        self.playwright: Optional[Playwright] = None
        self.browser: Optional[Browser] = None
        self.page: Optional[Page] = None
        self._lock = asyncio.Lock()

    @classmethod
    def get_instance(cls) -> "BrowserManager":
        if cls._instance is None:
            cls._instance = BrowserManager()
        return cls._instance

    async def get_page(self) -> Page:
        async with self._lock:
            if self.page is None or self.page.is_closed():
                if self.playwright is None:
                    self.playwright = await async_playwright().start()
                if self.browser is None or not self.browser.is_connected():
                    self.browser = await self.playwright.chromium.launch(
                        headless=True,
                        args=["--no-sandbox", "--disable-setuid-sandbox"],
                    )
                context = await self.browser.new_context(
                    viewport={"width": 1280, "height": 800},
                    user_agent=(
                        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
                        "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
                    ),
                )
                self.page = await context.new_page()
            return self.page

    async def close(self):
        async with self._lock:
            if self.page:
                try:
                    await self.page.close()
                except Exception:
                    pass
                self.page = None
            if self.browser:
                try:
                    await self.browser.close()
                except Exception:
                    pass
                self.browser = None
            if self.playwright:
                try:
                    await self.playwright.stop()
                except Exception:
                    pass
                self.playwright = None


@function_tool
async def open_browser(context: RunContext, url: str) -> str:
    """Opens a headless web browser and navigates to the specified URL.

    Args:
        url: The web URL to open (e.g. 'https://github.com' or 'https://en.wikipedia.org').
    """
    logger.info(f"Opening browser at: {url}")
    manager = BrowserManager.get_instance()
    try:
        page = await manager.get_page()
        response = await page.goto(url, wait_until="domcontentloaded", timeout=15000)
        title = await page.title()
        status = response.status if response else "Unknown"
        return f"Browser opened at {url}. Page Title: '{title}' (Status: {status})"
    except Exception as e:
        logger.error(f"Failed to open browser at {url}: {e}")
        return f"Could not open browser at {url}: {str(e)}"


@function_tool
async def navigate(context: RunContext, url: str) -> str:
    """Navigates the currently active browser session to a new URL.

    Args:
        url: The destination web URL.
    """
    logger.info(f"Navigating browser to: {url}")
    manager = BrowserManager.get_instance()
    try:
        page = await manager.get_page()
        response = await page.goto(url, wait_until="domcontentloaded", timeout=15000)
        title = await page.title()
        status = response.status if response else "Unknown"
        return f"Successfully navigated to {url}. Title: '{title}' (Status: {status})"
    except Exception as e:
        logger.error(f"Failed to navigate to {url}: {e}")
        return f"Failed to navigate to {url}: {str(e)}"


@function_tool
async def click_element(context: RunContext, selector: str) -> str:
    """Clicks a button, link, or input element on the current webpage using a CSS selector or text label.

    Args:
        selector: CSS selector, button name, or text label to click.
    """
    logger.info(f"Clicking element: {selector}")
    manager = BrowserManager.get_instance()
    try:
        page = await manager.get_page()
        await page.click(selector, timeout=8000)
        await page.wait_for_timeout(1000)  # Brief delay for state transition
        title = await page.title()
        return f"Element '{selector}' clicked successfully. Current page title: '{title}'"
    except Exception as e:
        logger.error(f"Failed to click element {selector}: {e}")
        return f"Error clicking element '{selector}': {str(e)}"


@function_tool
async def take_screenshot(context: RunContext, filename: str = "screenshot.png") -> str:
    """Takes a screenshot of the current webpage and saves it to nimmy_workspace/.

    Args:
        filename: Target image filename (e.g. 'page_preview.png').
    """
    logger.info(f"Capturing screenshot: {filename}")
    manager = BrowserManager.get_instance()
    try:
        page = await manager.get_page()
        dest = WORKSPACE_DIR / filename
        await page.screenshot(path=str(dest), full_page=False)
        return f"Screenshot captured and saved to nimmy_workspace/{filename}"
    except Exception as e:
        logger.error(f"Failed to capture screenshot: {e}")
        return f"Failed to take screenshot: {str(e)}"


@function_tool
async def get_page_content(context: RunContext) -> str:
    """Extracts the visible text content from the currently open webpage."""
    manager = BrowserManager.get_instance()
    try:
        page = await manager.get_page()
        title = await page.title()
        text = await page.inner_text("body")
        truncated = text[:3000].replace("\n", " ").strip()
        return f"Page '{title}' Content:\n{truncated}..."
    except Exception as e:
        logger.error(f"Failed to get page content: {e}")
        return f"Failed to extract page content: {str(e)}"
