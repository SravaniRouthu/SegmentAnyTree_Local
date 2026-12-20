"""Minimal visdom stub so torchnet imports succeed during SAT inference."""


class Visdom:
    def __init__(self, *args, **kwargs):
        pass

    def line(self, *args, **kwargs):
        pass

    def scatter(self, *args, **kwargs):
        pass

    def image(self, *args, **kwargs):
        pass

    def text(self, *args, **kwargs):
        pass

    def close(self, *args, **kwargs):
        pass
