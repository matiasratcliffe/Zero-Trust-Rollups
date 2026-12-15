from colorama import Fore, Style
from datetime import datetime

class Logger:
    """File logger with decorators that trace the calls of classes and methods."""
    colors = Fore
    loggingActive = True
    indentationLevel = 0
    encoding = "utf8"
    logsFile = "logs.txt"

    def log(message, color=Fore.GREEN, raw=False, logIndentation=None, indentationPattern="| ", logsFile=None, encoding=None):
        """Append the message to the log file, timestamped and indented unless raw is set."""
        if encoding == None:
            encoding = Logger.encoding
        if logsFile == None:
            logsFile = Logger.logsFile
        if logIndentation == None:
            logIndentation = Logger.indentationLevel
        indentation = logIndentation * indentationPattern
        message += Style.RESET_ALL + "\n"
        message = message if raw else f"[{datetime.now().strftime('%m-%d %H:%M:%S')}] {indentation}{message}"
        if Logger.loggingActive:
            with open(logsFile, "a", encoding=encoding) as f:
                f.write(color + message)  # To follow the log from PowerShell: [console]::bufferwidth = 327;cls;Get-Content -Encoding UTF8 -Path "logs.txt" -Wait
    
    def LogClassMethods(color=Fore.WHITE):
        """Return a class decorator that adds call logging to every callable attribute except __str__."""
        def classDecorator(classToDecorate):
            """Wrap the callable attributes of the class with LogMethod and return the class."""
            exclusion_list = ["__str__"]
            for name, obj in vars(classToDecorate).items():
                if name not in exclusion_list and callable(obj):
                    setattr(classToDecorate, name, Logger.LogMethod(methodPrefix=f"{classToDecorate.__name__}.", color=color)(obj))
            return classToDecorate
        return classDecorator

    def LogMethod(methodPrefix='', color=Fore.WHITE):
        """Return a decorator that logs each call of a method with its arguments and return value."""
        def methodDecorator(methodToDecorate):
            """Return the logging wrapper of the given method."""
            def decoratedMethod(*args, **kwargs):
                """Log the call, run the method one indentation level deeper and log its return value."""
                Logger.log(f"┌Called {methodPrefix}{methodToDecorate.__name__} with args: {args} {kwargs}", color=color)
                Logger.indentationLevel += 1
                returnVal = methodToDecorate(*args, **kwargs)
                Logger.indentationLevel -= 1
                Logger.log(f"└Returned from {methodPrefix}{methodToDecorate.__name__}: {returnVal}", color=color)
                return returnVal
            return decoratedMethod
        return methodDecorator